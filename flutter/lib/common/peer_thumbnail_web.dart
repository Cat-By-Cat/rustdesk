import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:get/get.dart';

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

class PeerThumbnailManager {
  final _zero = 0.obs;

  RxInt versionFor(String peerId) => _zero;

  String? cachedPath(String peerId) => null;

  Future<void> onThumbnailUpdated(String peerId) async {}

  Future<void> captureFirstThumbnailIfMissing(FFI ffi, String peerId) async {}
}

final peerThumbnailManager = PeerThumbnailManager();

Widget buildPeerThumbnailImage(String imagePath, {required Widget fallback}) =>
    fallback;
