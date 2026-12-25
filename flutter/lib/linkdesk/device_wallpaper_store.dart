import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'desktop_thumbnail_store.dart';
import 'smart_device_store.dart';

/// Represents a decoded, validated real OS wallpaper snapshot read from the
/// local machine (Windows / macOS / Linux).
class LocalWallpaperSnapshot {
  const LocalWallpaperSnapshot({
    required this.bytes,
    required this.extension,
    required this.mimeType,
    required this.hash,
    required this.sourcePath,
  });

  final Uint8List bytes;
  final String extension;
  final String mimeType;
  final String hash;
  final String sourcePath;
}

/// Persisted metadata for a cached real wallpaper entry (either `localSelf` or
/// a remote synced peer wallpaper).
class CachedWallpaperRecord {
  const CachedWallpaperRecord({
    required this.hash,
    required this.fileName,
    required this.source,
    required this.updatedAt,
    this.sourcePath = '',
    this.lastUploadedHash = '',
  });

  final String hash;
  final String fileName;
  final String source; // 'local_self' | 'synced'
  final DateTime updatedAt;
  final String sourcePath;
  final String lastUploadedHash;

  Map<String, dynamic> toJson() => {
        'hash': hash,
        'fileName': fileName,
        'source': source,
        'updatedAt': updatedAt.toIso8601String(),
        if (sourcePath.isNotEmpty) 'sourcePath': sourcePath,
        if (lastUploadedHash.isNotEmpty) 'lastUploadedHash': lastUploadedHash,
      };

  static CachedWallpaperRecord? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final hash = (raw['hash'] ?? '').toString().trim();
    final fileName = (raw['fileName'] ?? '').toString().trim();
    if (hash.isEmpty || fileName.isEmpty) return null;
    return CachedWallpaperRecord(
      hash: hash,
      fileName: fileName,
      source: (raw['source'] ?? 'synced').toString(),
      updatedAt: DateTime.tryParse((raw['updatedAt'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      sourcePath: (raw['sourcePath'] ?? '').toString(),
      lastUploadedHash: (raw['lastUploadedHash'] ?? '').toString(),
    );
  }

  CachedWallpaperRecord copyWith({
    String? hash,
    String? fileName,
    String? source,
    DateTime? updatedAt,
    String? sourcePath,
    String? lastUploadedHash,
  }) {
    return CachedWallpaperRecord(
      hash: hash ?? this.hash,
      fileName: fileName ?? this.fileName,
      source: source ?? this.source,
      updatedAt: updatedAt ?? this.updatedAt,
      sourcePath: sourcePath ?? this.sourcePath,
      lastUploadedHash: lastUploadedHash ?? this.lastUploadedHash,
    );
  }
}

/// Content-addressed real desktop wallpaper cache & sync engine modeled after
/// UU Remote's `getWallpaperPath` -> `/api/v1/device/wallpaper` -> `video_image`
/// architecture.
///
/// - Reads the real active desktop wallpaper from the local OS (Windows
///   `TranscodedWallpaper` / Registry, macOS Finder/Wallpaper, Linux GNOME).
/// - Caches both local self wallpaper and synced remote peer wallpapers under a
///   D-drive-preferred directory (`D:\LinkDesk\wallpapers` on Windows).
/// - Exposes an HTTP sync protocol (`PUT/GET /api/v1/device/<id>/wallpaper`
///   with `If-None-Match` / `X-Wallpaper-Hash`) ready for self-hosted server
///   or LAN peer synchronization across Windows and macOS endpoints.
class DeviceWallpaperStore {
  DeviceWallpaperStore._();

  static const int maxWallpaperBytes = 20 * 1024 * 1024; // 20 MB safety cap
  static String? customDirectoryForTest;
  static String? customWindowsStockDirForTest;
  static Future<LocalWallpaperSnapshot?> Function()? localReaderOverrideForTest;

  /// Resolves the host OS's built-in Windows 11 Bloom Light/Dark wallpaper
  /// file directly from `%WINDIR%\Web\Wallpaper\Windows\` without bundling
  /// third-party Microsoft imagery into the repository.
  static File? resolveWindowsStockWallpaper({required bool isDark}) {
    if (!Platform.isWindows && customWindowsStockDirForTest == null) {
      return null;
    }
    final dir = customWindowsStockDirForTest ??
        p.join(
          Platform.environment['WINDIR'] ?? r'C:\Windows',
          'Web',
          'Wallpaper',
          'Windows',
        );
    final names = isDark
        ? const ['img19.jpg', 'img0.jpg']
        : const ['img0.jpg', 'img19.jpg'];
    for (final name in names) {
      final f = File(p.join(dir, name));
      if (f.existsSync()) return f;
    }
    return null;
  }

  static bool _manifestLoaded = false;
  static String _syncServerUrl = '';
  static CachedWallpaperRecord? _localSelf;
  static final Map<String, CachedWallpaperRecord> _devices =
      <String, CachedWallpaperRecord>{};

  static String get syncServerUrl {
    _ensureManifestLoadedSync();
    return _syncServerUrl;
  }

  static CachedWallpaperRecord? get localSelfRecord {
    _ensureManifestLoadedSync();
    return _localSelf;
  }

  /// Resets in-memory state (used by unit tests switching temp directories).
  static void resetForTest() {
    _manifestLoaded = false;
    _syncServerUrl = '';
    _localSelf = null;
    _devices.clear();
  }

  /// Resolves the persistent wallpaper cache directory, preferring D: drive on
  /// Windows per disk-deployment policy.
  static String resolveWallpapersDir() {
    if (customDirectoryForTest != null) return customDirectoryForTest!;
    if (Platform.isWindows) {
      final exeDir = p.dirname(Platform.resolvedExecutable);
      if (exeDir.toLowerCase().startsWith(r'd:\')) {
        return p.join(exeDir, 'wallpapers');
      }
      if (Directory(r'D:\LinkDesk').existsSync()) {
        return r'D:\LinkDesk\wallpapers';
      }
      if (Directory(r'D:\').existsSync()) {
        return r'D:\LinkDesk\wallpapers';
      }
      final localAppData = Platform.environment['LOCALAPPDATA'];
      if (localAppData != null && localAppData.isNotEmpty) {
        return p.join(localAppData, 'LinkDesk', 'wallpapers');
      }
    }
    final home = Platform.environment['HOME'] ?? Directory.current.path;
    return p.join(home, '.linkdesk', 'wallpapers');
  }

  static File _manifestFile() => File(p.join(resolveWallpapersDir(), 'manifest.json'));

  /// Deterministic dual-32-bit FNV-1a content hash (16 lowercase hex chars,
  /// strictly unsigned across native 64-bit VM and web runtimes).
  static String computeContentHash(Uint8List bytes) {
    const int prime = 0x01000193;
    int h1 = 0x811c9dc5;
    int h2 = 0x9e3779b9;
    for (int i = 0; i < bytes.length; i++) {
      final b = bytes[i];
      h1 ^= b;
      h1 = (h1 * prime) & 0xFFFFFFFF;
      h2 ^= (b ^ (i & 0xFF));
      h2 = (h2 * prime) & 0xFFFFFFFF;
    }
    h1 ^= bytes.length & 0xFFFFFFFF;
    h1 = (h1 * prime) & 0xFFFFFFFF;
    h2 ^= (bytes.length >> 8) & 0xFFFFFFFF;
    h2 = (h2 * prime) & 0xFFFFFFFF;
    return h1.toRadixString(16).padLeft(8, '0') +
        h2.toRadixString(16).padLeft(8, '0');
  }

  /// Validates magic bytes and returns `(extension, mimeType)` for supported
  /// raster image formats (`jpg`, `png`, `webp`, `bmp`), or `null` if invalid.
  static ({String extension, String mimeType})? detectImageFormat(
      Uint8List bytes) {
    if (bytes.length < 12 || bytes.length > maxWallpaperBytes) return null;
    // JPEG: FF D8 FF
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return (extension: '.jpg', mimeType: 'image/jpeg');
    }
    // PNG: 89 50 4E 47 0D 0A 1A 0A
    if (bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return (extension: '.png', mimeType: 'image/png');
    }
    // WebP: RIFF....WEBP
    if (bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return (extension: '.webp', mimeType: 'image/webp');
    }
    // BMP: 42 4D
    if (bytes[0] == 0x42 && bytes[1] == 0x4D) {
      return (extension: '.bmp', mimeType: 'image/bmp');
    }
    return null;
  }

  static void _ensureManifestLoadedSync() {
    if (_manifestLoaded) return;
    _manifestLoaded = true;
    try {
      final file = _manifestFile();
      if (!file.existsSync()) return;
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) return;
      _syncServerUrl = (decoded['syncServerUrl'] ?? '').toString().trim();
      _localSelf = CachedWallpaperRecord.fromJson(decoded['localSelf']);
      _devices.clear();
      final rawDevices = decoded['devices'];
      if (rawDevices is Map) {
        rawDevices.forEach((key, value) {
          final rec = CachedWallpaperRecord.fromJson(value);
          if (rec != null && key is String && key.isNotEmpty) {
            _devices[key] = rec;
          }
        });
      }
    } catch (e) {
      debugPrint('[LinkDesk] read wallpaper manifest failed: $e');
    }
  }

  static Future<void> _saveManifest() async {
    try {
      final dir = Directory(resolveWallpapersDir());
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final payload = jsonEncode({
        'version': 1,
        'syncServerUrl': _syncServerUrl,
        if (_localSelf != null) 'localSelf': _localSelf!.toJson(),
        'devices': _devices.map((k, v) => MapEntry(k, v.toJson())),
      });
      final target = _manifestFile();
      final tmp = File(
          '${target.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
      await tmp.writeAsString(payload, flush: true);
      if (await target.exists()) {
        await target.delete();
      }
      await tmp.rename(target.path);
    } catch (e) {
      debugPrint('[LinkDesk] save wallpaper manifest failed: $e');
    }
  }

  /// Updates the optional self-hosted wallpaper sync server base URL
  /// (e.g. `http://192.168.1.10:21120`). Empty string disables remote sync.
  static Future<void> setSyncServerUrl(String url) async {
    _ensureManifestLoadedSync();
    final normalized = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (_syncServerUrl == normalized) return;
    _syncServerUrl = normalized;
    await _saveManifest();
  }

  /// Reads the local OS's real active desktop wallpaper into memory.
  static Future<LocalWallpaperSnapshot?> readLocalOsWallpaper() async {
    if (localReaderOverrideForTest != null) {
      return localReaderOverrideForTest!();
    }
    if (Platform.isWindows) {
      return _readWindowsWallpaper();
    }
    if (Platform.isMacOS) {
      return _readMacOsWallpaper();
    }
    if (Platform.isLinux) {
      return _readLinuxWallpaper();
    }
    return null;
  }

  static Future<LocalWallpaperSnapshot?> _readWindowsWallpaper() async {
    final candidates = <String>[];
    final appData = Platform.environment['APPDATA'];
    if (appData != null && appData.isNotEmpty) {
      candidates.add(p.join(
          appData, 'Microsoft', 'Windows', 'Themes', 'TranscodedWallpaper'));
    }
    try {
      final res = await Process.run(
        'reg',
        const ['query', r'HKCU\Control Panel\Desktop', '/v', 'WallPaper'],
        runInShell: false,
      );
      if (res.exitCode == 0) {
        final out = res.stdout.toString();
        final match = RegExp(r'WallPaper\s+REG_SZ\s+(.+)').firstMatch(out);
        final regPath = match?.group(1)?.trim() ?? '';
        if (regPath.isNotEmpty) {
          candidates.add(regPath);
        }
      }
    } catch (e) {
      debugPrint('[LinkDesk] query Windows wallpaper registry failed: $e');
    }

    for (final path in candidates) {
      final snap = await _loadSnapshotFromFile(path);
      if (snap != null) return snap;
    }
    return null;
  }

  static Future<LocalWallpaperSnapshot?> _readMacOsWallpaper() async {
    try {
      final res = await Process.run(
        'osascript',
        const [
          '-e',
          'tell application "Finder" to get POSIX path of (desktop picture as alias)',
        ],
      );
      if (res.exitCode == 0) {
        final rawPath = res.stdout.toString().trim();
        if (rawPath.isNotEmpty) {
          final snap = await _loadSnapshotFromFile(rawPath);
          if (snap != null) return snap;
        }
      }
    } catch (e) {
      debugPrint('[LinkDesk] read macOS desktop wallpaper failed: $e');
    }
    return null;
  }

  static Future<LocalWallpaperSnapshot?> _readLinuxWallpaper() async {
    try {
      final res = await Process.run(
        'gsettings',
        const ['get', 'org.gnome.desktop.background', 'picture-uri'],
      );
      if (res.exitCode == 0) {
        final raw = res.stdout.toString().trim().replaceAll("'", '');
        if (raw.startsWith('file://')) {
          final uri = Uri.tryParse(raw);
          if (uri != null) {
            return _loadSnapshotFromFile(uri.toFilePath());
          }
        }
      }
    } catch (e) {
      debugPrint('[LinkDesk] read Linux desktop wallpaper failed: $e');
    }
    return null;
  }

  static Future<LocalWallpaperSnapshot?> _loadSnapshotFromFile(
      String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final stat = await file.stat();
      if (stat.size <= 0 || stat.size > maxWallpaperBytes) return null;
      final bytes = await file.readAsBytes();
      final fmt = detectImageFormat(bytes);
      if (fmt == null) return null;
      return LocalWallpaperSnapshot(
        bytes: bytes,
        extension: fmt.extension,
        mimeType: fmt.mimeType,
        hash: computeContentHash(bytes),
        sourcePath: path,
      );
    } catch (e) {
      debugPrint('[LinkDesk] load wallpaper file "$path" failed: $e');
      return null;
    }
  }

  /// Refreshes the cached copy of THIS machine's real OS wallpaper.
  /// No-ops cleanly if the content hash has not changed.
  static Future<DesktopThumbnailEntry?> refreshLocalSelfWallpaper() async {
    _ensureManifestLoadedSync();
    final snap = await readLocalOsWallpaper();
    if (snap == null) return resolveLocalSelfWallpaper();

    final prev = _localSelf;
    final dir = Directory(resolveWallpapersDir());
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    if (prev != null && prev.hash == snap.hash) {
      final existing = File(p.join(dir.path, prev.fileName));
      if (await existing.exists()) {
        return resolveLocalSelfWallpaper();
      }
    }

    final fileName = 'self_${snap.hash}${snap.extension}';
    final destFile = File(p.join(dir.path, fileName));
    final tmpFile = File(
        '${destFile.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
    try {
      await tmpFile.writeAsBytes(snap.bytes, flush: true);
      if (await destFile.exists()) {
        await destFile.delete();
      }
      await tmpFile.rename(destFile.path);
      if (prev != null && prev.fileName != fileName) {
        final oldFile = File(p.join(dir.path, prev.fileName));
        if (await oldFile.exists()) {
          unawaited(oldFile.delete().catchError((_) => oldFile));
        }
      }
      _localSelf = CachedWallpaperRecord(
        hash: snap.hash,
        fileName: fileName,
        source: 'local_self',
        updatedAt: DateTime.now(),
        sourcePath: snap.sourcePath,
        lastUploadedHash: prev?.lastUploadedHash ?? '',
      );
      await _saveManifest();
      DesktopThumbnailStore.notifyChanged();
      return resolveLocalSelfWallpaper();
    } catch (e) {
      debugPrint('[LinkDesk] cache local self wallpaper failed: $e');
      if (await tmpFile.exists()) {
        unawaited(tmpFile.delete().catchError((_) => tmpFile));
      }
      return resolveLocalSelfWallpaper();
    }
  }

  /// Returns the cached real desktop wallpaper of THIS local machine, if ready.
  static DesktopThumbnailEntry? resolveLocalSelfWallpaper() {
    _ensureManifestLoadedSync();
    final rec = _localSelf;
    if (rec == null) return null;
    final file = File(p.join(resolveWallpapersDir(), rec.fileName));
    if (!file.existsSync()) return null;
    try {
      final stat = file.statSync();
      if (stat.size <= 0) return null;
      return DesktopThumbnailEntry(file: file, modifiedAt: stat.modified);
    } catch (e) {
      debugPrint('[LinkDesk] stat local self wallpaper failed: $e');
      return null;
    }
  }

  /// Stores a validated real wallpaper received from a remote peer or sync
  /// server for [rawTargetKey] (device ID, RustDesk ID, or IP).
  static Future<bool> saveSyncedWallpaperForKey(
    String rawTargetKey,
    Uint8List bytes, {
    String source = 'synced',
  }) async {
    _ensureManifestLoadedSync();
    final key = DesktopThumbnailStore.sanitizePeerKey(rawTargetKey);
    if (key.isEmpty) return false;
    final fmt = detectImageFormat(bytes);
    if (fmt == null) return false;

    final hash = computeContentHash(bytes);
    final dir = Directory(resolveWallpapersDir());
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final prev = _devices[key];
    if (prev != null && prev.hash == hash) {
      final existing = File(p.join(dir.path, prev.fileName));
      if (await existing.exists()) return true;
    }

    final fileName = '${key}_$hash${fmt.extension}';
    final destFile = File(p.join(dir.path, fileName));
    final tmpFile = File(
        '${destFile.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
    try {
      await tmpFile.writeAsBytes(bytes, flush: true);
      if (await destFile.exists()) {
        await destFile.delete();
      }
      await tmpFile.rename(destFile.path);
      if (prev != null && prev.fileName != fileName) {
        final oldFile = File(p.join(dir.path, prev.fileName));
        if (await oldFile.exists()) {
          unawaited(oldFile.delete().catchError((_) => oldFile));
        }
      }
      _devices[key] = CachedWallpaperRecord(
        hash: hash,
        fileName: fileName,
        source: source,
        updatedAt: DateTime.now(),
      );
      await _saveManifest();
      DesktopThumbnailStore.notifyChanged();
      return true;
    } catch (e) {
      debugPrint('[LinkDesk] save synced wallpaper failed for $key: $e');
      if (await tmpFile.exists()) {
        unawaited(tmpFile.delete().catchError((_) => tmpFile));
      }
      return false;
    }
  }

  /// Resolves a real synced remote wallpaper across all configured identifiers
  /// of [device] (device ID, RustDesk ID, LAN address, Tailscale address).
  static DesktopThumbnailEntry? resolveSyncedForDevice(SmartDevice device) {
    _ensureManifestLoadedSync();
    return resolveSyncedForKeys([
      device.uid,
      device.rustdeskId,
      device.lanAddress,
      device.tailscaleAddress,
    ]);
  }

  static DesktopThumbnailEntry? resolveSyncedForKeys(Iterable<String> rawKeys) {
    _ensureManifestLoadedSync();
    DesktopThumbnailEntry? newest;
    for (final raw in rawKeys) {
      final key = DesktopThumbnailStore.sanitizePeerKey(raw);
      if (key.isEmpty) continue;
      final rec = _devices[key];
      if (rec == null) continue;
      final file = File(p.join(resolveWallpapersDir(), rec.fileName));
      if (!file.existsSync()) continue;
      try {
        final stat = file.statSync();
        if (stat.size <= 0) continue;
        if (newest == null || stat.modified.isAfter(newest.modifiedAt)) {
          newest = DesktopThumbnailEntry(file: file, modifiedAt: stat.modified);
        }
      } catch (e) {
        debugPrint('[LinkDesk] stat synced wallpaper failed for $key: $e');
      }
    }
    return newest;
  }

  /// Returns whether [device] currently has a real synced remote wallpaper.
  static bool hasSyncedWallpaper(SmartDevice device) =>
      resolveSyncedForDevice(device) != null;

  /// Uploads THIS device's cached real OS wallpaper to a LinkDesk/self-hosted
  /// wallpaper sync server (`PUT /api/v1/device/<id>/wallpaper`).
  /// Skips network transfer automatically when the local hash was already uploaded.
  static Future<bool> uploadLocalWallpaper({
    required String selfDeviceId,
    String? serverUrl,
    String? authToken,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    _ensureManifestLoadedSync();
    final base = (serverUrl ?? _syncServerUrl).trim().replaceAll(RegExp(r'/+$'), '');
    final deviceKey = DesktopThumbnailStore.sanitizePeerKey(selfDeviceId);
    if (base.isEmpty || deviceKey.isEmpty) return false;

    await refreshLocalSelfWallpaper();
    final rec = _localSelf;
    if (rec == null) return false;
    if (rec.lastUploadedHash == rec.hash) return true;

    final file = File(p.join(resolveWallpapersDir(), rec.fileName));
    if (!await file.exists()) return false;
    final bytes = await file.readAsBytes();
    final fmt = detectImageFormat(bytes);
    if (fmt == null) return false;

    final uri = Uri.tryParse('$base/api/v1/device/$deviceKey/wallpaper');
    if (uri == null) return false;

    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.putUrl(uri).timeout(timeout);
      req.headers.set(HttpHeaders.contentTypeHeader, fmt.mimeType);
      req.headers.set('X-Wallpaper-Hash', rec.hash);
      if (authToken != null && authToken.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $authToken');
      }
      req.add(bytes);
      final resp = await req.close().timeout(timeout);
      await resp.drain<void>();
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        _localSelf = rec.copyWith(lastUploadedHash: rec.hash);
        await _saveManifest();
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('[LinkDesk] upload local wallpaper failed: $e');
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Fetches a remote device's real OS wallpaper from a LinkDesk/self-hosted
  /// sync server (`GET /api/v1/device/<id>/wallpaper`) with ETag caching.
  static Future<bool> fetchRemoteWallpaper({
    required String localDeviceKey,
    required String remoteDeviceId,
    String? serverUrl,
    String? authToken,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    _ensureManifestLoadedSync();
    final base = (serverUrl ?? _syncServerUrl).trim().replaceAll(RegExp(r'/+$'), '');
    final remoteKey = DesktopThumbnailStore.sanitizePeerKey(remoteDeviceId);
    final localKey = DesktopThumbnailStore.sanitizePeerKey(localDeviceKey);
    if (base.isEmpty || remoteKey.isEmpty || localKey.isEmpty) return false;

    final uri = Uri.tryParse('$base/api/v1/device/$remoteKey/wallpaper');
    if (uri == null) return false;

    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(uri).timeout(timeout);
      final cached = _devices[localKey];
      if (cached != null && cached.hash.isNotEmpty) {
        req.headers.set(HttpHeaders.ifNoneMatchHeader, '"${cached.hash}"');
      }
      if (authToken != null && authToken.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $authToken');
      }
      final resp = await req.close().timeout(timeout);
      if (resp.statusCode == HttpStatus.notModified) {
        await resp.drain<void>();
        return true;
      }
      if (resp.statusCode != HttpStatus.ok) {
        await resp.drain<void>();
        return false;
      }
      final builder = BytesBuilder(copy: false);
      int total = 0;
      await for (final chunk in resp.timeout(timeout)) {
        total += chunk.length;
        if (total > maxWallpaperBytes) {
          return false;
        }
        builder.add(chunk);
      }
      return saveSyncedWallpaperForKey(localKey, builder.takeBytes());
    } catch (e) {
      debugPrint('[LinkDesk] fetch remote wallpaper failed ($remoteKey): $e');
      return false;
    } finally {
      client.close(force: true);
    }
  }
}
