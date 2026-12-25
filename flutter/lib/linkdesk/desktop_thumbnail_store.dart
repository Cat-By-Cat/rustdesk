import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:path/path.dart' as p;

import 'device_wallpaper_store.dart';
import 'smart_device_store.dart';

class DesktopThumbnailEntry {
  const DesktopThumbnailEntry({
    required this.file,
    required this.modifiedAt,
  });

  final File file;
  final DateTime modifiedAt;

  String get cacheKey =>
      '${file.path}:${modifiedAt.millisecondsSinceEpoch}';
}

/// Manages lightweight local 16:9 desktop preview thumbnails captured silently
/// from real remote sessions (no cloud server or Rust DLL modification needed).
class DesktopThumbnailStore {
  DesktopThumbnailStore._();

  static final Map<String, DateTime> _silentSessions = <String, DateTime>{};
  static const Duration silentCaptureTtl = Duration(seconds: 15);

  /// Incremented when covers/thumbnails change or the main window regains focus
  /// so preview widgets refresh locally without rebuilding the entire home shell.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static void notifyChanged() {
    revision.value = revision.value + 1;
  }

  static String? customDirectoryForTest;

  static String resolveThumbsDir() {
    if (customDirectoryForTest != null) return customDirectoryForTest!;
    if (Platform.isWindows) {
      final localAppData = Platform.environment['LOCALAPPDATA'];
      if (localAppData != null && localAppData.isNotEmpty) {
        return p.join(localAppData, 'LinkDesk', 'thumbs');
      }
    }
    final home = Platform.environment['HOME'] ?? Directory.current.path;
    return p.join(home, '.linkdesk', 'thumbs');
  }

  /// Normalizes an IP, host:port, or RustDesk ID into a safe filename key.
  static String sanitizePeerKey(String raw) {
    final cleaned = SmartRouteClassifier.normalizeInput(raw).toLowerCase();
    if (cleaned.isEmpty) return '';
    return cleaned.replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(
          RegExp(r'^_+|_+$'),
          '',
        );
  }

  static File? fileForTarget(String rawTarget) {
    final key = sanitizePeerKey(rawTarget);
    if (key.isEmpty) return null;
    return File(p.join(resolveThumbsDir(), '$key.png'));
  }

  /// Resolves the active cover image for [device] according to its `coverMode`:
  /// - `os_wallpaper` (default): returns the device's synced real OS wallpaper
  ///   from [DeviceWallpaperStore] if cached; otherwise `null` so the UI renders
  ///   the crisp photorealistic OS default wallpaper.
  /// - `custom_image`: returns the user-selected custom cover file if valid.
  /// - `live_capture`: returns the latest opt-in silently captured screen PNG.
  static DesktopThumbnailEntry? resolveCoverForDevice(SmartDevice device) {
    switch (device.coverMode) {
      case SmartDeviceCoverMode.customImage:
        final rawPath = device.customCoverPath.trim();
        if (rawPath.isEmpty) return null;
        final customFile = File(rawPath);
        if (!customFile.existsSync()) return null;
        try {
          final stat = customFile.statSync();
          if (stat.size <= 0) return null;
          return DesktopThumbnailEntry(
            file: customFile,
            modifiedAt: stat.modified,
          );
        } catch (e) {
          debugPrint('[LinkDesk] custom cover stat failed: $e');
          return null;
        }
      case SmartDeviceCoverMode.liveCapture:
        return resolveLatestForDevice(device);
      case SmartDeviceCoverMode.osWallpaper:
      default:
        return DeviceWallpaperStore.resolveSyncedForDevice(device);
    }
  }

  /// Silent in-session screenshot capture is strictly opt-in per device.
  static bool shouldAutoCaptureForTarget(
    String target, {
    SmartDeviceStore? store,
  }) {
    final device =
        (store ?? SmartDeviceStore.instance).findByAnyAddress(target);
    return device?.coverMode == SmartDeviceCoverMode.liveCapture;
  }

  /// Resolves the newest cached thumbnail across all configured routes of a
  /// SmartDevice (LAN, Tailscale, RustDesk ID).
  static DesktopThumbnailEntry? resolveLatestForDevice(SmartDevice device) {
    return resolveLatestForTargets([
      device.lanAddress,
      device.tailscaleAddress,
      device.rustdeskId,
    ]);
  }

  static DesktopThumbnailEntry? resolveLatestForTargets(
      Iterable<String> targets) {
    DesktopThumbnailEntry? newest;
    for (final raw in targets) {
      final file = fileForTarget(raw);
      if (file == null || !file.existsSync()) continue;
      try {
        final stat = file.statSync();
        if (stat.size <= 0) continue;
        if (newest == null || stat.modified.isAfter(newest.modifiedAt)) {
          newest = DesktopThumbnailEntry(
            file: file,
            modifiedAt: stat.modified,
          );
        }
      } catch (e) {
        debugPrint('[LinkDesk] thumbnail stat failed for $raw: $e');
      }
    }
    return newest;
  }

  static String formatUpdatedTime(DateTime dt, {DateTime? now}) {
    final ref = now ?? DateTime.now();
    final diff = ref.difference(dt);
    if (diff.inMinutes < 1) return '刚刚更新';
    if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
    if (diff.inHours < 24 && dt.day == ref.day) {
      return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    }
    return '${dt.month}/${dt.day} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  /// Marks the next `screenshot` callback for [sessionId] as a silent
  /// background thumbnail capture so FfiModel does not show the Save-As dialog.
  static void markSilentCapture(SessionID sessionId, {DateTime? now}) {
    _silentSessions[sessionId.toString()] = now ?? DateTime.now();
  }

  static void clearSilentCapture(SessionID sessionId) {
    _silentSessions.remove(sessionId.toString());
  }

  static bool consumeSilentCapture(SessionID sessionId, {DateTime? now}) {
    final markedAt = _silentSessions.remove(sessionId.toString());
    if (markedAt == null) return false;
    final ref = now ?? DateTime.now();
    return ref.difference(markedAt) <= silentCaptureTtl;
  }

  /// Saves Rust's cached screenshot PNG to a temp file, downscales it to a
  /// lightweight crisp thumbnail (default max width 760px), and atomically
  /// writes it to `%LOCALAPPDATA%\LinkDesk\thumbs\<peer>.png`.
  static Future<bool> saveFromRustCache({
    required SessionID sessionId,
    required String peerId,
    int maxWidth = 760,
  }) async {
    final destFile = fileForTarget(peerId);
    if (destFile == null) {
      await bind.sessionHandleScreenshot(sessionId: sessionId, action: '2');
      return false;
    }

    final dir = Directory(p.dirname(destFile.path));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final stamp = DateTime.now().microsecondsSinceEpoch;
    final rawTmp = File(p.join(dir.path, '_raw_$stamp.png'));
    try {
      final err = await bind.sessionHandleScreenshot(
        sessionId: sessionId,
        action: '0:${rawTmp.path}',
      );
      if (err.isNotEmpty || !await rawTmp.exists()) {
        return false;
      }
      final rawBytes = await rawTmp.readAsBytes();
      if (rawBytes.isEmpty) return false;

      Uint8List outputBytes = rawBytes;
      try {
        final codec = await ui.instantiateImageCodec(
          rawBytes,
          targetWidth: maxWidth,
        );
        final frame = await codec.getNextFrame();
        final byteData =
            await frame.image.toByteData(format: ui.ImageByteFormat.png);
        frame.image.dispose();
        codec.dispose();
        if (byteData != null) {
          outputBytes = byteData.buffer.asUint8List();
        }
      } catch (e) {
        debugPrint('[LinkDesk] thumbnail downscale fallback to raw: $e');
      }

      final outTmp = File('${destFile.path}.$stamp.tmp');
      try {
        await outTmp.writeAsBytes(outputBytes, flush: true);
        if (await destFile.exists()) {
          await destFile.delete();
        }
        await outTmp.rename(destFile.path);
        notifyChanged();
      } finally {
        if (await outTmp.exists()) {
          try {
            await outTmp.delete();
          } catch (e) {
            debugPrint('[LinkDesk] cleanup temp thumb failed: $e');
          }
        }
      }
      return true;
    } catch (e) {
      debugPrint('[LinkDesk] failed to save desktop thumbnail: $e');
      return false;
    } finally {
      if (await rawTmp.exists()) {
        try {
          await rawTmp.delete();
        } catch (e) {
          debugPrint('[LinkDesk] cleanup raw thumb failed: $e');
        }
      }
    }
  }
}
