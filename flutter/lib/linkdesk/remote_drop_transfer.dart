import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/file_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;

import 'apple_theme.dart';

/// Quick-jump folder entry for local or remote file manager panes.
class QuickFolderShortcut {
  const QuickFolderShortcut({
    required this.label,
    required this.path,
    required this.icon,
  });

  final String label;
  final String path;
  final IconData icon;
}

/// Ordered candidate directories for dropping local files onto a remote desktop
/// canvas: prefers the remote Desktop folder first, then falls back to home.
List<({String label, String path})> resolveRemoteDropCandidates(
  String remoteHome, {
  required bool isRemoteWindows,
}) {
  final home = remoteHome.trim();
  if (home.isEmpty) return const [];
  final sep = isRemoteWindows ? r'\' : '/';
  final trimmed = home.endsWith(sep) && home.length > 1
      ? home.substring(0, home.length - 1)
      : home;
  final desktopPath = '$trimmed${sep}Desktop';
  return [
    (label: '对方桌面', path: desktopPath),
    (label: '对方主目录', path: home),
  ];
}

/// Builds everyday quick-jump folders (Home, Desktop, Downloads, Documents)
/// from a user home path.
List<QuickFolderShortcut> resolveCommonQuickFolders(
  String homePath, {
  required bool isWindows,
}) {
  final home = homePath.trim();
  if (home.isEmpty) return const [];
  final sep = isWindows ? r'\' : '/';
  final trimmed = home.endsWith(sep) && home.length > 1
      ? home.substring(0, home.length - 1)
      : home;
  return [
    QuickFolderShortcut(
      label: '主目录',
      path: home,
      icon: Icons.home_outlined,
    ),
    QuickFolderShortcut(
      label: '桌面',
      path: '$trimmed${sep}Desktop',
      icon: Icons.desktop_windows_outlined,
    ),
    QuickFolderShortcut(
      label: '下载',
      path: '$trimmed${sep}Downloads',
      icon: Icons.download_outlined,
    ),
    QuickFolderShortcut(
      label: '文档',
      path: '$trimmed${sep}Documents',
      icon: Icons.description_outlined,
    ),
  ];
}

/// Converts OS-dropped local file/directory paths into RustDesk [Entry] items
/// with accurate `entryType` (`1` = directory, `4` = file) and byte size.
List<Entry> buildLocalEntriesFromPaths(Iterable<String> paths) {
  final entries = <Entry>[];
  final seen = <String>{};
  for (final raw in paths) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || !seen.add(trimmed)) continue;
    final type = FileSystemEntity.typeSync(trimmed);
    if (type == FileSystemEntityType.notFound) continue;
    final isDir = type == FileSystemEntityType.directory;
    var size = 0;
    if (!isDir) {
      try {
        size = File(trimmed).lengthSync();
      } catch (_) {
        size = 0;
      }
    }
    final name = p.basename(trimmed);
    if (name.isEmpty) continue;
    entries.add(Entry()
      ..entryType = isDir ? 1 : 4
      ..path = trimmed
      ..name = name
      ..size = size);
  }
  return entries;
}

String formatTransferByteSize(int bytes) {
  if (bytes < 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024.0;
  var unitIndex = 0;
  while (value >= 1024 && unitIndex < units.length - 1) {
    value /= 1024.0;
    unitIndex++;
  }
  final decimals = value >= 100 ? 0 : (value >= 10 ? 1 : 2);
  return '${value.toStringAsFixed(decimals)} ${units[unitIndex]}';
}

String formatTransferSpeed(double bytesPerSec) {
  if (bytesPerSec <= 0) return '';
  return '${formatTransferByteSize(bytesPerSec.round())}/s';
}

enum DropTransferPhase {
  idle,
  connecting,
  transferring,
  completed,
  error,
}

class DropTransferProgressSnapshot {
  const DropTransferProgressSnapshot({
    required this.phase,
    this.itemCount = 0,
    this.firstItemName = '',
    this.targetLabel = '对方桌面',
    this.progress = 0.0,
    this.speedBytesPerSec = 0.0,
    this.finishedBytes = 0,
    this.totalBytes = 0,
    this.errorMessage = '',
  });

  static const DropTransferProgressSnapshot idle =
      DropTransferProgressSnapshot(phase: DropTransferPhase.idle);

  final DropTransferPhase phase;
  final int itemCount;
  final String firstItemName;
  final String targetLabel;
  final double progress;
  final double speedBytesPerSec;
  final int finishedBytes;
  final int totalBytes;
  final String errorMessage;

  bool get isVisible => phase != DropTransferPhase.idle;
}

/// Manages a lazy, token-authenticated background `ConnType.fileTransfer`
/// sub-session so desktop users can drop local files directly onto a remote
/// desktop canvas without re-entering a password or opening a separate window.
class RemoteDropTransferController {
  RemoteDropTransferController({
    required this.peerId,
    required this.parentFfi,
    required this.getOverlayKeyState,
    this.forceRelay,
  });

  final String peerId;
  final FFI parentFfi;
  final OverlayKeyState Function() getOverlayKeyState;
  final bool? forceRelay;

  final ValueNotifier<DropTransferProgressSnapshot> snapshot =
      ValueNotifier<DropTransferProgressSnapshot>(
          DropTransferProgressSnapshot.idle);

  FFI? _transferFfi;
  Worker? _jobWorker;
  Timer? _autoDismissTimer;
  Timer? _idleCloseTimer;
  bool _disposed = false;
  bool _starting = false;
  String _resolvedTargetPath = '';
  String _resolvedTargetLabel = '对方桌面';
  bool _resolvedTargetWindows = false;
  final Set<int> _trackedJobIds = <int>{};
  String _batchFirstName = '';
  int _batchItemCount = 0;

  Future<void> enqueueLocalPaths(List<String> paths) async {
    if (_disposed) return;
    final pi = parentFfi.ffiModel.pi;
    if (!pi.isSet.value) {
      showToast('请等待远程桌面连接完成后再拖入文件');
      return;
    }
    if (parentFfi.ffiModel.viewOnly) {
      showToast('当前为只读观看模式，暂不可发送文件');
      return;
    }
    if (parentFfi.ffiModel.permissions['file'] == false) {
      showToast('对方未开启文件传输权限');
      return;
    }

    final entries = buildLocalEntriesFromPaths(paths);
    if (entries.isEmpty) {
      showToast('未检测到可发送的本地文件');
      return;
    }

    _autoDismissTimer?.cancel();
    _idleCloseTimer?.cancel();
    _batchFirstName = entries.first.name;
    _batchItemCount = entries.length;

    try {
      final ready = await _ensureTransferChannelReady();
      if (!ready || _disposed) return;

      final transferFfi = _transferFfi;
      if (transferFfi == null) return;

      final items = SelectedItems(isLocal: true);
      for (final e in entries) {
        items.add(e);
      }

      final targetDir = FileDirectory()..path = _resolvedTargetPath;
      final targetOptions = DirectoryOptions()
        ..home = transferFfi.fileModel.remoteController.homePath
        ..isWindows = _resolvedTargetWindows
        ..showHidden = false;
      final targetData = DirectoryData(targetDir, targetOptions);

      final beforeIds = transferFfi.fileModel.jobController.jobTable
          .map((j) => j.id)
          .toSet();
      await transferFfi.fileModel.localController.sendFiles(items, targetData);
      for (final j in transferFfi.fileModel.jobController.jobTable) {
        if (!beforeIds.contains(j.id)) {
          _trackedJobIds.add(j.id);
        }
      }
      _syncSnapshotFromJobs();
    } catch (e) {
      if (_disposed) return;
      debugPrint('[Gdesk] drop transfer failed: $e');
      snapshot.value = DropTransferProgressSnapshot(
        phase: DropTransferPhase.error,
        itemCount: _batchItemCount,
        firstItemName: _batchFirstName,
        targetLabel: _resolvedTargetLabel,
        errorMessage: '发送失败，可点击「文件管理器」重试',
      );
      _scheduleAutoDismiss(const Duration(seconds: 6));
    }
  }

  Future<bool> _ensureTransferChannelReady() async {
    if (_transferFfi != null && _resolvedTargetPath.isNotEmpty) {
      return true;
    }
    if (_starting) {
      // Wait briefly if another drop triggered channel setup concurrently.
      for (var i = 0; i < 60 && _starting && !_disposed; i++) {
        await Future.delayed(const Duration(milliseconds: 150));
      }
      return _transferFfi != null && _resolvedTargetPath.isNotEmpty;
    }

    _starting = true;
    snapshot.value = DropTransferProgressSnapshot(
      phase: DropTransferPhase.connecting,
      itemCount: _batchItemCount,
      firstItemName: _batchFirstName,
      targetLabel: '对方桌面',
    );

    try {
      final connToken =
          bind.sessionGetConnToken(sessionId: parentFfi.sessionId);
      final loginMethod = bind.sessionGetCommonSync(
            sessionId: parentFfi.sessionId,
            key: 'login_method',
            param: '',
          ) ??
          '';

      final f = FFI(null);
      f.dialogManager.setOverlayState(getOverlayKeyState());
      f.start(
        peerId,
        isFileTransfer: true,
        loginMethod: loginMethod,
        connToken: connToken,
        forceRelay: forceRelay,
      );
      _transferFfi = f;

      _jobWorker?.dispose();
      _jobWorker = ever(f.fileModel.jobController.jobTable, (_) {
        if (!_disposed) _syncSnapshotFromJobs();
      });

      // Wait up to 12 seconds for remote home directory handshake.
      final deadline = DateTime.now().add(const Duration(seconds: 12));
      while (!_disposed && DateTime.now().isBefore(deadline)) {
        final home = f.fileModel.remoteController.homePath.trim();
        if (home.isNotEmpty) {
          break;
        }
        await Future.delayed(const Duration(milliseconds: 120));
      }

      if (_disposed) {
        await _closeChannel();
        return false;
      }

      final remoteHome = f.fileModel.remoteController.homePath.trim();
      if (remoteHome.isEmpty) {
        await _closeChannel();
        snapshot.value = DropTransferProgressSnapshot(
          phase: DropTransferPhase.error,
          itemCount: _batchItemCount,
          firstItemName: _batchFirstName,
          errorMessage: '文件通道连接超时，请通过「工具 → 文件传输」发送',
        );
        _scheduleAutoDismiss(const Duration(seconds: 6));
        return false;
      }

      final remoteIsWin =
          parentFfi.ffiModel.pi.platform == kPeerPlatformWindows ||
              remoteHome.contains(r':\');
      _resolvedTargetWindows = remoteIsWin;
      final candidates = resolveRemoteDropCandidates(
        remoteHome,
        isRemoteWindows: remoteIsWin,
      );

      // Probe Desktop first so dropped files land right on the visible desktop;
      // fall back cleanly to remote home if Desktop does not exist.
      var chosenPath = remoteHome;
      var chosenLabel = '对方主目录';
      if (candidates.isNotEmpty) {
        final desktopCandidate = candidates.first;
        try {
          await f.fileModel.fileFetcher
              .fetchDirectory(desktopCandidate.path, false, false)
              .timeout(const Duration(seconds: 3));
          chosenPath = desktopCandidate.path;
          chosenLabel = desktopCandidate.label;
        } catch (_) {
          chosenPath = remoteHome;
          chosenLabel = '对方主目录';
        }
      }
      _resolvedTargetPath = chosenPath;
      _resolvedTargetLabel = chosenLabel;
      return true;
    } finally {
      _starting = false;
    }
  }

  void _syncSnapshotFromJobs() {
    final f = _transferFfi;
    if (f == null || _trackedJobIds.isEmpty) return;

    final tracked = f.fileModel.jobController.jobTable
        .where((j) => _trackedJobIds.contains(j.id))
        .toList();
    if (tracked.isEmpty) return;

    var totalBytes = 0;
    var finishedBytes = 0;
    var speed = 0.0;
    var activeCount = 0;
    var errorCount = 0;
    var doneCount = 0;
    String lastErr = '';

    for (final job in tracked) {
      totalBytes += job.totalSize;
      finishedBytes +=
          job.state == JobState.done ? job.totalSize : job.finishedSize;
      if (job.state == JobState.inProgress || job.state == JobState.none) {
        activeCount++;
        speed += job.speed;
      } else if (job.state == JobState.done) {
        doneCount++;
      } else if (job.state == JobState.error) {
        errorCount++;
        if (job.err.trim().isNotEmpty) {
          lastErr = job.err.trim();
        }
      }
    }

    final progress = totalBytes > 0
        ? (finishedBytes / totalBytes).clamp(0.0, 1.0)
        : (activeCount == 0 ? 1.0 : 0.0);

    if (activeCount > 0) {
      _autoDismissTimer?.cancel();
      _idleCloseTimer?.cancel();
      snapshot.value = DropTransferProgressSnapshot(
        phase: DropTransferPhase.transferring,
        itemCount: tracked.length,
        firstItemName: _batchFirstName.isNotEmpty
            ? _batchFirstName
            : tracked.first.jobName,
        targetLabel: _resolvedTargetLabel,
        progress: progress,
        speedBytesPerSec: speed,
        finishedBytes: finishedBytes,
        totalBytes: totalBytes,
      );
      return;
    }

    if (errorCount > 0 && doneCount == 0) {
      snapshot.value = DropTransferProgressSnapshot(
        phase: DropTransferPhase.error,
        itemCount: tracked.length,
        firstItemName: _batchFirstName,
        targetLabel: _resolvedTargetLabel,
        errorMessage: lastErr.isNotEmpty ? '传输失败：$lastErr' : '传输失败或已取消',
      );
      _scheduleAutoDismiss(const Duration(seconds: 5));
      _scheduleIdleClose();
      return;
    }

    snapshot.value = DropTransferProgressSnapshot(
      phase: DropTransferPhase.completed,
      itemCount: tracked.length,
      firstItemName: _batchFirstName,
      targetLabel: _resolvedTargetLabel,
      progress: 1.0,
      finishedBytes: totalBytes,
      totalBytes: totalBytes,
    );
    _trackedJobIds.clear();
    _scheduleAutoDismiss(const Duration(seconds: 4));
    _scheduleIdleClose();
  }

  Future<void> cancelActiveJobs() async {
    final f = _transferFfi;
    if (f == null) {
      dismissBanner();
      return;
    }
    final activeIds = f.fileModel.jobController.jobTable
        .where((j) =>
            _trackedJobIds.contains(j.id) &&
            (j.state == JobState.inProgress || j.state == JobState.none))
        .map((j) => j.id)
        .toList();
    for (final id in activeIds) {
      await f.fileModel.jobController.cancelJob(id);
    }
    _trackedJobIds.clear();
    dismissBanner();
    showToast('已取消文件发送');
    _scheduleIdleClose();
  }

  void dismissBanner() {
    _autoDismissTimer?.cancel();
    if (!_disposed) {
      snapshot.value = DropTransferProgressSnapshot.idle;
    }
  }

  void _scheduleAutoDismiss(Duration delay) {
    _autoDismissTimer?.cancel();
    _autoDismissTimer = Timer(delay, () {
      if (!_disposed) {
        snapshot.value = DropTransferProgressSnapshot.idle;
      }
    });
  }

  void _scheduleIdleClose() {
    _idleCloseTimer?.cancel();
    _idleCloseTimer = Timer(const Duration(seconds: 45), () {
      if (!_disposed && _trackedJobIds.isEmpty) {
        unawaited(_closeChannel());
      }
    });
  }

  Future<void> _closeChannel() async {
    _jobWorker?.dispose();
    _jobWorker = null;
    final f = _transferFfi;
    _transferFfi = null;
    _resolvedTargetPath = '';
    if (f != null) {
      try {
        await f.fileModel.close();
      } catch (_) {}
      try {
        await f.close();
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _autoDismissTimer?.cancel();
    _idleCloseTimer?.cancel();
    await _closeChannel();
    snapshot.dispose();
  }
}

/// Full-canvas translucent drop-zone veil displayed while dragging local files
/// over an active remote desktop session.
class RemoteDropHoverOverlay extends StatelessWidget {
  const RemoteDropHoverOverlay({
    super.key,
    this.targetLabel = '对方桌面',
  });

  final String targetLabel;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        key: const Key('gdesk_remote_drop_overlay'),
        color: const Color(0x99121110),
        alignment: Alignment.center,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 340),
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 22),
          decoration: BoxDecoration(
            color: const Color(0xEB221F1D),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: const Color(0xFFF0C6A4).withOpacity(0.55),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.36),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: const Color(0xFFF0C6A4).withOpacity(0.16),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.file_upload_outlined,
                  size: 26,
                  color: Color(0xFFF0C6A4),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                '松开即可发送到对方电脑',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFFAF8F5),
                  fontFamilyFallback: AppleText.fontFallback,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                '将自动保存到$targetLabel（无需重复验证）',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFFC2BAB2),
                  fontFamilyFallback: AppleText.fontFallback,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact floating progress toast rendered in the bottom-right corner of the
/// remote canvas during and right after drag-and-drop file transfer.
class RemoteDropProgressCard extends StatelessWidget {
  const RemoteDropProgressCard({
    super.key,
    required this.snapshot,
    this.onCancel,
    this.onOpenFileManager,
    this.onDismiss,
  });

  final DropTransferProgressSnapshot snapshot;
  final VoidCallback? onCancel;
  final VoidCallback? onOpenFileManager;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    if (!snapshot.isVisible) return const SizedBox.shrink();

    final String title;
    final String subtitle;
    final IconData icon;
    final Color accentColor;
    final showProgress = snapshot.phase == DropTransferPhase.connecting ||
        snapshot.phase == DropTransferPhase.transferring;

    final fileSummary = snapshot.itemCount > 1
        ? '${snapshot.firstItemName} 等 ${snapshot.itemCount} 项'
        : snapshot.firstItemName;

    switch (snapshot.phase) {
      case DropTransferPhase.connecting:
        title = '正在准备文件通道…';
        subtitle = fileSummary;
        icon = Icons.sync_rounded;
        accentColor = LinkDeskSessionPalette.accent;
        break;
      case DropTransferPhase.transferring:
        final pct = '${(snapshot.progress * 100).round()}%';
        final speed = formatTransferSpeed(snapshot.speedBytesPerSec);
        title = '正在发送至${snapshot.targetLabel} · $pct';
        subtitle = speed.isNotEmpty ? '$fileSummary · $speed' : fileSummary;
        icon = Icons.file_upload_outlined;
        accentColor = LinkDeskSessionPalette.accent;
        break;
      case DropTransferPhase.completed:
        title = '已发送至${snapshot.targetLabel}';
        subtitle = fileSummary;
        icon = Icons.check_circle_rounded;
        accentColor = LinkDeskSessionPalette.green;
        break;
      case DropTransferPhase.error:
        title = '文件发送未完成';
        subtitle = snapshot.errorMessage.isNotEmpty
            ? snapshot.errorMessage
            : fileSummary;
        icon = Icons.error_outline_rounded;
        accentColor = LinkDeskSessionPalette.red;
        break;
      case DropTransferPhase.idle:
        return const SizedBox.shrink();
    }

    return Container(
      key: const Key('gdesk_remote_drop_progress_card'),
      width: 316,
      padding: const EdgeInsets.fromLTRB(13, 11, 10, 11),
      decoration: BoxDecoration(
        color: const Color(0xEE1D1C1B),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: Colors.white.withOpacity(0.14),
          width: 0.9,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.35),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: accentColor),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFF5F5F7),
                        fontFamilyFallback: AppleText.fontFallback,
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFFA1A1A6),
                          fontFamilyFallback: AppleText.fontFallback,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (snapshot.phase == DropTransferPhase.transferring &&
                  onCancel != null)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(42, 26),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    foregroundColor: LinkDeskSessionPalette.red,
                  ),
                  onPressed: onCancel,
                  child: const Text('取消', style: TextStyle(fontSize: 11.5)),
                )
              else if (onDismiss != null)
                IconButton(
                  tooltip: '关闭提示',
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 26, minHeight: 26),
                  iconSize: 15,
                  color: const Color(0xFF98989F),
                  icon: const Icon(Icons.close_rounded),
                  onPressed: onDismiss,
                ),
            ],
          ),
          if (showProgress) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                minHeight: 3.5,
                value: snapshot.phase == DropTransferPhase.connecting
                    ? null
                    : snapshot.progress.clamp(0.0, 1.0),
                backgroundColor: Colors.white.withOpacity(0.12),
                valueColor: AlwaysStoppedAnimation<Color>(accentColor),
              ),
            ),
          ],
          if ((snapshot.phase == DropTransferPhase.completed ||
                  snapshot.phase == DropTransferPhase.error) &&
              onOpenFileManager != null) ...[
            const SizedBox(height: 7),
            Align(
              alignment: Alignment.centerRight,
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: onOpenFileManager,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  child: Text(
                    '打开文件管理器 →',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFF0C6A4),
                      fontFamilyFallback: AppleText.fontFallback,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
