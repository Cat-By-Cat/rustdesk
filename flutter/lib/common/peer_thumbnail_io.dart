import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

const String _kThumbnailDirName = 'peer_thumbnails';
const int _kMaxThumbnailWidth = 480;
const Duration _kCaptureSettleDelay = Duration(milliseconds: 500);
const Duration _kScreenshotTimeout = Duration(seconds: 10);
const Duration _kScreenshotPollInterval = Duration(milliseconds: 150);

String normalizePeerThumbnailId(String peerId) =>
    peerId.trim().replaceAll(' ', '');

String peerThumbnailFileName(String peerId) {
  final normalized = normalizePeerThumbnailId(peerId);
  if (RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(normalized)) {
    return '$normalized.png';
  }
  final sanitized = normalized.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  final suffix = normalized.hashCode.toUnsigned(32).toRadixString(16);
  return '${sanitized}_$suffix.png';
}

({int width, int height})? _pngDimensions(Uint8List bytes) {
  if (bytes.length < 24) return null;
  const sig = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  for (var i = 0; i < sig.length; i++) {
    if (bytes[i] != sig[i]) return null;
  }
  final bd = ByteData.sublistView(bytes, 16, 24);
  final width = bd.getUint32(0, Endian.big);
  final height = bd.getUint32(4, Endian.big);
  if (width <= 0 || height <= 0) return null;
  return (width: width, height: height);
}

Future<Uint8List?> _downscalePngBytes(
  Uint8List pngBytes, {
  int maxWidth = _kMaxThumbnailWidth,
}) async {
  final dims = _pngDimensions(pngBytes);
  if (dims != null && dims.width <= maxWidth) {
    return pngBytes;
  }
  int? targetWidth;
  int? targetHeight;
  if (dims != null && dims.width > maxWidth) {
    targetWidth = maxWidth;
    targetHeight = (dims.height * maxWidth / dims.width).round().clamp(1, dims.height);
  }
  final codec = await ui.instantiateImageCodec(
    pngBytes,
    targetWidth: targetWidth,
    targetHeight: targetHeight,
  );
  try {
    final frame = await codec.getNextFrame();
    try {
      if (targetWidth == null && frame.image.width > maxWidth) {
        return _encodeUiImageThumbnail(frame.image, maxWidth: maxWidth);
      }
      final byteData =
          await frame.image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return null;
      return byteData.buffer
          .asUint8List(byteData.offsetInBytes, byteData.lengthInBytes);
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

Future<Uint8List?> _encodeUiImageThumbnail(
  ui.Image source, {
  int maxWidth = _kMaxThumbnailWidth,
}) async {
  final origW = source.width;
  final origH = source.height;
  if (origW <= 0 || origH <= 0) return null;
  final targetW = origW > maxWidth ? maxWidth : origW;
  final targetH = origW > maxWidth
      ? (origH * maxWidth / origW).round().clamp(1, origH)
      : origH;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawImageRect(
    source,
    Rect.fromLTWH(0, 0, origW.toDouble(), origH.toDouble()),
    Rect.fromLTWH(0, 0, targetW.toDouble(), targetH.toDouble()),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  final scaled = await picture.toImage(targetW, targetH);
  picture.dispose();
  try {
    final byteData = await scaled.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) return null;
    return byteData.buffer
        .asUint8List(byteData.offsetInBytes, byteData.lengthInBytes);
  } finally {
    scaled.dispose();
  }
}

class PeerThumbnailManager {
  Future<Directory?>? _dirFuture;
  final Map<String, String?> _pathCache = {};
  final Set<String> _loadingPeers = {};
  final Set<String> _capturingPeers = {};
  final Map<String, RxInt> _versions = {};

  RxInt versionFor(String peerId) {
    final key = normalizePeerThumbnailId(peerId);
    return _versions.putIfAbsent(key, () => 0.obs);
  }

  String? cachedPath(String peerId) {
    final key = normalizePeerThumbnailId(peerId);
    if (key.isEmpty || key == '...') return null;
    if (_pathCache.containsKey(key)) {
      return _pathCache[key];
    }
    if (!_loadingPeers.contains(key)) {
      unawaited(_loadThumbnailPath(key));
    }
    return null;
  }

  Future<Directory?> _getThumbnailDir() {
    return _dirFuture ??= () async {
      try {
        final baseDir = await getApplicationSupportDirectory();
        final dir = Directory(path.join(baseDir.path, _kThumbnailDirName));
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        return dir;
      } catch (e) {
        debugPrint('PeerThumbnail: failed to resolve directory: $e');
        _dirFuture = null;
        return null;
      }
    }();
  }

  Future<File?> _thumbnailFileFor(String peerId) async {
    final key = normalizePeerThumbnailId(peerId);
    if (key.isEmpty) return null;
    final dir = await _getThumbnailDir();
    if (dir == null) return null;
    return File(path.join(dir.path, peerThumbnailFileName(key)));
  }

  Future<String?> _loadThumbnailPath(String key) async {
    if (_loadingPeers.contains(key)) return _pathCache[key];
    _loadingPeers.add(key);
    try {
      final file = await _thumbnailFileFor(key);
      String? resolved;
      if (file != null && await file.exists()) {
        try {
          if (await file.length() > 0) {
            resolved = file.path;
          }
        } catch (_) {}
      }
      final changed = !_pathCache.containsKey(key) || _pathCache[key] != resolved;
      _pathCache[key] = resolved;
      if (changed && resolved != null) {
        versionFor(key).value++;
      }
      return resolved;
    } finally {
      _loadingPeers.remove(key);
    }
  }

  Future<void> onThumbnailUpdated(String peerId) async {
    final key = normalizePeerThumbnailId(peerId);
    if (key.isEmpty) return;
    final oldPath = _pathCache[key];
    final file = await _thumbnailFileFor(key);
    String? newPath;
    if (file != null && await file.exists()) {
      try {
        if (await file.length() > 0) {
          newPath = file.path;
        }
      } catch (_) {}
    }
    for (final p in {oldPath, newPath}) {
      if (p != null) {
        try {
          await FileImage(File(p)).evict();
        } catch (_) {}
      }
    }
    _pathCache[key] = newPath;
    versionFor(key).value++;
  }

  Future<void> captureFirstThumbnailIfMissing(FFI ffi, String peerId) async {
    final key = normalizePeerThumbnailId(peerId);
    if (key.isEmpty || key == '...' || _capturingPeers.contains(key)) return;

    final targetFile = await _thumbnailFileFor(key);
    if (targetFile == null) return;
    try {
      if (await targetFile.exists() && await targetFile.length() > 0) {
        return;
      }
    } catch (_) {}

    _capturingPeers.add(key);
    try {
      await Future.delayed(_kCaptureSettleDelay);
      if (ffi.closed) return;

      Uint8List? pngBytes;
      if (isDesktop) {
        pngBytes = await _captureViaRemoteScreenshot(ffi);
      }
      if (pngBytes == null && !ffi.closed) {
        final uiImage = ffi.imageModel.image;
        if (uiImage != null) {
          pngBytes = await _encodeUiImageThumbnail(uiImage);
        }
      }
      if (pngBytes == null || pngBytes.isEmpty) return;

      await _writeFileAtomically(targetFile, pngBytes);
      _pathCache[key] = targetFile.path;

      if (isDesktop) {
        try {
          await rustDeskWinManager.call(
            WindowType.Main,
            kWindowEventPeerThumbnailUpdated,
            key,
          );
        } catch (e) {
          debugPrint('PeerThumbnail: failed to notify main window: $e');
        }
      } else {
        await onThumbnailUpdated(key);
      }
    } catch (e) {
      debugPrint('PeerThumbnail: capture failed for $key: $e');
    } finally {
      _capturingPeers.remove(key);
    }
  }

  Future<Uint8List?> _captureViaRemoteScreenshot(FFI ffi) async {
    final supported = bind.sessionGetCommonSync(
          sessionId: ffi.sessionId,
          key: 'is_screenshot_supported',
          param: '',
        ) ==
        'true';
    if (!supported) return null;

    final curDisplay = ffi.ffiModel.pi.currentDisplay;
    final displayCount = ffi.ffiModel.pi.displays.length;
    final displayIdx =
        (curDisplay >= 0 && curDisplay < displayCount) ? curDisplay : 0;

    final requestId = 'thumb_${const Uuid().v4()}';
    final tmpFile = File(
      path.join(Directory.systemTemp.path, 'rustdesk_$requestId.png'),
    );
    try {
      await bind.sessionTakeMcpScreenshot(
        sessionId: ffi.sessionId,
        display: displayIdx,
        requestId: requestId,
      );
      final deadline = DateTime.now().add(_kScreenshotTimeout);
      while (!ffi.closed && DateTime.now().isBefore(deadline)) {
        final error = await bind.sessionSaveMcpScreenshot(
          sessionId: ffi.sessionId,
          requestId: requestId,
          path: tmpFile.path,
        );
        if (error != null) {
          if (error.isNotEmpty) {
            debugPrint('PeerThumbnail: remote screenshot failed: $error');
            return null;
          }
          final rawBytes = await tmpFile.readAsBytes();
          if (rawBytes.isEmpty) return null;
          return await _downscalePngBytes(rawBytes);
        }
        await Future.delayed(_kScreenshotPollInterval);
      }
      return null;
    } finally {
      try {
        if (await tmpFile.exists()) {
          await tmpFile.delete();
        }
      } catch (_) {}
    }
  }

  Future<void> _writeFileAtomically(File targetFile, Uint8List bytes) async {
    final tmpFile = File('${targetFile.path}.${const Uuid().v4()}.tmp');
    try {
      await tmpFile.writeAsBytes(bytes, flush: true);
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await tmpFile.rename(targetFile.path);
    } catch (_) {
      try {
        if (await tmpFile.exists()) {
          await tmpFile.delete();
        }
      } catch (_) {}
      await targetFile.writeAsBytes(bytes, flush: true);
    }
  }
}

final peerThumbnailManager = PeerThumbnailManager();

Widget buildPeerThumbnailImage(String imagePath, {required Widget fallback}) {
  return Image.file(
    File(imagePath),
    fit: BoxFit.cover,
    width: double.infinity,
    height: double.infinity,
    gaplessPlayback: true,
    filterQuality: FilterQuality.medium,
    errorBuilder: (_, __, ___) => fallback,
  );
}
