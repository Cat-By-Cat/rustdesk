import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart';
import 'package:flutter_hbb/common/widgets/toolbar.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/chat_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

import 'apple_theme.dart';
import 'device_dialogs.dart';
import 'session_popover_host.dart';
import 'session_safety_dialogs.dart';

/// Unified macOS Control-Center 2-column action grid popover uniting
/// file transfer, terminal, audio, clipboard, privacy screen, recording,
/// screenshot, chat/voice, power actions, and toolbar opacity.
class SessionToolsPopover extends StatefulWidget {
  const SessionToolsPopover({
    super.key,
    required this.id,
    required this.ffi,
    required this.onClose,
  });

  final String id;
  final FFI ffi;
  final VoidCallback onClose;

  @override
  State<SessionToolsPopover> createState() => _SessionToolsPopoverState();
}

class _SessionToolsPopoverState extends State<SessionToolsPopover> {
  bool _showAdvanced = false;
  String _savedOsPassword = '';
  bool _autoUnlockEnabled = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadOsPasswordState());
  }

  Future<void> _loadOsPasswordState() async {
    try {
      final pwd =
          await bind.sessionGetOption(sessionId: ffi.sessionId, arg: 'os-password') ??
              '';
      final auto =
          await bind.sessionGetOption(sessionId: ffi.sessionId, arg: 'auto-login') ==
              'Y';
      if (mounted) {
        setState(() {
          _savedOsPassword = pwd;
          _autoUnlockEnabled = auto;
        });
      }
    } catch (_) {}
  }

  Future<void> _openOsPasswordDialog(BuildContext rootContext,
      {bool allowUnlockNow = true}) async {
    LinkDeskPopoverState.isOpen.value = true;
    try {
      ffi.inputModel.enterOrLeave(false);
    } catch (_) {}
    try {
      if (!rootContext.mounted) return;
      final res = await showLinkDeskOsPasswordDialog(
        rootContext,
        deviceName: pi.hostname.isNotEmpty ? pi.hostname : widget.id,
        initialPassword: _savedOsPassword,
        initialAutoUnlock:
            _savedOsPassword.isEmpty ? true : _autoUnlockEnabled,
        allowUnlockNow: allowUnlockNow,
      );
      if (res == null) return;
      await bind.sessionPeerOption(
        sessionId: ffi.sessionId,
        name: 'os-password',
        value: res.clear ? '' : res.password,
      );
      await bind.sessionPeerOption(
        sessionId: ffi.sessionId,
        name: 'auto-login',
        value: (!res.clear && res.autoUnlock) ? 'Y' : '',
      );
      if (mounted) {
        setState(() {
          _savedOsPassword = res.clear ? '' : res.password;
          _autoUnlockEnabled = !res.clear && res.autoUnlock;
        });
      }
      if (res.clear) {
        showToast('已清除该设备的锁屏密码');
      } else if (res.unlockNow && res.password.isNotEmpty) {
        await bind.sessionInputOsPassword(
          sessionId: ffi.sessionId,
          value: res.password,
        );
        showToast('已保存并发送锁屏密码解锁');
      } else {
        showToast(res.autoUnlock
            ? '已保存锁屏密码，下次连接将自动解锁'
            : '已保存锁屏密码');
      }
    } finally {
      LinkDeskPopoverState.isOpen.value = false;
    }
  }

  FFI get ffi => widget.ffi;
  PeerInfo get pi => ffi.ffiModel.pi;
  Map<String, bool> get perms => ffi.ffiModel.permissions;

  void _connectWithToken({
    bool isFileTransfer = false,
    bool isTerminal = false,
    bool isTcpTunneling = false,
    bool isViewCamera = false,
  }) {
    final connToken = bind.sessionGetConnToken(sessionId: ffi.sessionId);
    final loginMethod = bind.sessionGetCommonSync(
          sessionId: ffi.sessionId,
          key: 'login_method',
          param: '',
        ) ??
        '';
    widget.onClose();
    connect(
      context,
      widget.id,
      loginMethod: loginMethod,
      isFileTransfer: isFileTransfer,
      isTerminal: isTerminal,
      isTcpTunneling: isTcpTunneling,
      isViewCamera: isViewCamera,
      connToken: connToken,
    );
  }

  bool get _audioMuted => bind.sessionGetToggleOptionSync(
        sessionId: ffi.sessionId,
        arg: 'disable-audio',
      );

  bool get _clipboardDisabled => bind.sessionGetToggleOptionSync(
        sessionId: ffi.sessionId,
        arg: 'disable-clipboard',
      );

  bool get _fileCopyPasteEnabled => bind.sessionGetToggleOptionSync(
        sessionId: ffi.sessionId,
        arg: kOptionEnableFileCopyPaste,
      );

  bool get _lockAfterEnd => bind.sessionGetToggleOptionSync(
        sessionId: ffi.sessionId,
        arg: 'lock-after-session-end',
      );

  @override
  Widget build(BuildContext context) {
    final privacyState = PrivacyModeState.find(widget.id);
    final privacyMenus =
        (pi.features.privacyMode || privacyState.isNotEmpty) &&
                (ffi.ffiModel.keyboard || privacyState.isNotEmpty)
            ? toolbarPrivacyMode(privacyState, context, widget.id, ffi)
            : const <TToggleMenu>[];
    final canAudio = perms['audio'] != false;
    final canClipboard =
        ffi.ffiModel.keyboard && !ffi.ffiModel.viewOnly && perms['clipboard'] != false;
    final isSupportFileCopyPasteOld = versionCmp(pi.version, '1.2.4') < 0 &&
        isWindows &&
        pi.platform == kPeerPlatformWindows;
    final isSupportFileCopyPasteNew = versionCmp(pi.version, '1.2.4') >= 0 &&
        bind.mainHasFileClipboard() &&
        pi.platformAdditions.containsKey(kPlatformAdditionsHasFileClipboard);
    final canFileCopyPaste = ffi.ffiModel.keyboard &&
        perms['file'] != false &&
        (isSupportFileCopyPasteOld || isSupportFileCopyPasteNew);
    final canRecord = !isWeb &&
        bind.mainGetLocalOption(key: kOptionHideRecordingButton) != 'Y' &&
        (ffi.recordingModel.start || perms['recording'] != false);
    final isScreenshotSupported = isDesktop &&
        bind.mainGetBuildinOption(key: kOptionHideToolbarScreenshot) != 'Y' &&
        bind.sessionGetCommonSync(
              sessionId: ffi.sessionId,
              key: 'is_screenshot_supported',
              param: '',
            ) ==
            'true';
    final canTerminal = isDesktop &&
        bind.mainGetBuildinOption(key: kOptionHideToolbarTerminal) != 'Y' &&
        !isTerminalMenuHidden();
    final canVoice = !isWeb &&
        bind.mainGetBuildinOption(key: kOptionHideToolbarVoiceCall) != 'Y';
    final canRestart = perms['restart'] != false &&
        (pi.platform == kPeerPlatformLinux ||
            pi.platform == kPeerPlatformWindows ||
            pi.platform == kPeerPlatformMacOS);

    final tiles = <Widget>[
      if (isDesktop)
        AppleDarkControlTile(
          icon: Icons.folder_outlined,
          label: '文件传输',
          onTap: () => _connectWithToken(isFileTransfer: true),
        ),
      if (canTerminal)
        AppleDarkControlTile(
          icon: Icons.terminal_rounded,
          label: '远程终端',
          onTap: () => _connectWithToken(isTerminal: true),
        ),
      if (canAudio)
        AppleDarkControlTile(
          icon: _audioMuted
              ? Icons.volume_off_rounded
              : Icons.volume_up_rounded,
          label: '远端声音',
          subtitle: _audioMuted ? '已静音' : '开启',
          active: !_audioMuted,
          onTap: () async {
            await bind.sessionToggleOption(
              sessionId: ffi.sessionId,
              value: 'disable-audio',
            );
            if (mounted) setState(() {});
          },
        ),
      if (canClipboard)
        AppleDarkControlTile(
          icon: Icons.content_paste_rounded,
          label: '剪贴板',
          subtitle: _clipboardDisabled ? '已关闭' : '同步中',
          active: !_clipboardDisabled,
          onTap: () async {
            await bind.sessionToggleOption(
              sessionId: ffi.sessionId,
              value: 'disable-clipboard',
            );
            if (mounted) setState(() {});
          },
        ),
      if (canFileCopyPaste)
        AppleDarkControlTile(
          icon: Icons.file_copy_outlined,
          label: '文件复制粘贴',
          subtitle: ffi.ffiModel.viewOnly
              ? '只读不可用'
              : (_fileCopyPasteEnabled ? 'Ctrl+C/V 可用' : '已关闭'),
          active: !ffi.ffiModel.viewOnly && _fileCopyPasteEnabled,
          enabled: !ffi.ffiModel.viewOnly,
          onTap: () async {
            await bind.sessionToggleOption(
              sessionId: ffi.sessionId,
              value: kOptionEnableFileCopyPaste,
            );
            if (mounted) setState(() {});
            showToast(
                _fileCopyPasteEnabled ? '已开启文件复制粘贴（Ctrl+C/V）' : '已关闭文件复制粘贴');
          },
        ),
      if (privacyMenus.isNotEmpty)
        Obx(() {
          final active = privacyState.isNotEmpty;
          return AppleDarkControlTile(
            icon: active
                ? Icons.visibility_off_rounded
                : Icons.privacy_tip_outlined,
            label: '防窥黑屏',
            subtitle: active ? '已开启' : null,
            active: active,
            activeColor: const Color(0xFFBF5AF2),
            onTap: () {
              final target = active
                  ? privacyMenus.firstWhere((m) => m.value,
                      orElse: () => privacyMenus.first)
                  : privacyMenus.first;
              target.onChanged?.call(!active);
              if (mounted) setState(() {});
            },
          );
        }),
      if (canRecord)
        AppleDarkControlTile(
          icon: ffi.recordingModel.start
              ? Icons.stop_circle_outlined
              : Icons.fiber_manual_record_rounded,
          label: ffi.recordingModel.start ? '停止录屏' : '屏幕录制',
          subtitle: ffi.recordingModel.start ? '录制中' : null,
          active: ffi.recordingModel.start,
          activeColor: const Color(0xFFFF453A),
          onTap: () {
            ffi.recordingModel.toggle();
            if (mounted) setState(() {});
          },
        ),
      if (isScreenshotSupported)
        AppleDarkControlTile(
          icon: Icons.camera_alt_outlined,
          label: '远端截屏',
          subtitle: ffi.ffiModel.timerScreenshot != null ? '冷却中…' : null,
          enabled: ffi.ffiModel.timerScreenshot == null,
          onTap: () {
            if (ffi.ffiModel.timerScreenshot != null) return;
            if (pi.currentDisplay == kAllDisplayValue) {
              widget.onClose();
              msgBox(
                ffi.sessionId,
                'custom-nook-nocancel-hasclose-info',
                'Take screenshot',
                'screenshot-merged-screen-not-supported-tip',
                '',
                ffi.dialogManager,
              );
              return;
            }
            bind.sessionTakeScreenshot(
                sessionId: ffi.sessionId, display: pi.currentDisplay);
            ffi.ffiModel.timerScreenshot = Timer(const Duration(seconds: 30), () {
              ffi.ffiModel.timerScreenshot = null;
            });
            widget.onClose();
            showToast('已触发远端截屏');
          },
        ),
      AppleDarkControlTile(
        icon: Icons.chat_bubble_outline_rounded,
        label: '文字聊天',
        onTap: () {
          widget.onClose();
          ffi.chatModel.changeCurrentKey(
              MessageKey(ffi.id, ChatModel.clientModeID));
          ffi.chatModel.toggleChatOverlay();
        },
      ),
      if (canVoice)
        Obx(() {
          final st = ffi.chatModel.voiceCallStatus.value;
          final inCall = st == VoiceCallStatus.connected ||
              st == VoiceCallStatus.waitingForResponse;
          return AppleDarkControlTile(
            icon: inCall ? Icons.call_end_rounded : Icons.mic_none_rounded,
            label: inCall ? '结束通话' : '语音通话',
            subtitle: st == VoiceCallStatus.connected
                ? '通话中'
                : (st == VoiceCallStatus.waitingForResponse ? '呼叫中…' : null),
            active: inCall,
            activeColor: const Color(0xFF30D158),
            onTap: () {
              if (inCall) {
                bind.sessionCloseVoiceCall(sessionId: ffi.sessionId);
              } else {
                bind.sessionRequestVoiceCall(sessionId: ffi.sessionId);
              }
              widget.onClose();
            },
          );
        }),
      AppleDarkControlTile(
        icon: Icons.refresh_rounded,
        label: '刷新画面',
        onTap: () {
          sessionRefreshVideo(ffi.sessionId, pi);
          widget.onClose();
          showToast('已刷新远程画面');
        },
      ),
      if (ffi.ffiModel.keyboard &&
          !ffi.ffiModel.viewOnly &&
          !ffi.ffiModel.isPeerAndroid &&
          bind.mainGetBuildinOption(key: kOptionHideToolbarOsPassword) != 'Y')
        AppleDarkControlTile(
          icon: Icons.lock_open_rounded,
          label: '解锁锁屏',
          subtitle: _savedOsPassword.isEmpty
              ? '未设置密码'
              : (_autoUnlockEnabled ? '自动解锁 · 点击输入' : '点击一键解锁'),
          active: _savedOsPassword.isNotEmpty && _autoUnlockEnabled,
          onTap: () {
            final rootContext =
                Navigator.of(context, rootNavigator: true).context;
            widget.onClose();
            if (_savedOsPassword.isNotEmpty) {
              unawaited(bind.sessionInputOsPassword(
                sessionId: ffi.sessionId,
                value: _savedOsPassword,
              ));
              showToast('已发送锁屏密码解锁');
            } else {
              unawaited(Future.microtask(() =>
                  _openOsPasswordDialog(rootContext, allowUnlockNow: true)));
            }
          },
        ),
      if (ffi.ffiModel.keyboard && !ffi.ffiModel.viewOnly)
        AppleDarkControlTile(
          icon: Icons.lock_outline_rounded,
          label: '远程锁屏',
          onTap: () {
            final rootContext =
                Navigator.of(context, rootNavigator: true).context;
            widget.onClose();
            unawaited(Future.microtask(() async {
              if (!rootContext.mounted) return;
              final confirmed = await showLinkDeskSessionConfirmDialog(
                rootContext,
                title: '锁定远端屏幕？',
                message: '将立即锁定对方系统桌面，后续需要输入对方系统密码重新解锁。',
                confirmLabel: '确认锁屏',
                icon: Icons.lock_outline_rounded,
                destructive: true,
              );
              if (confirmed) {
                await bind.sessionLockScreen(sessionId: ffi.sessionId);
              }
            }));
          },
        ),
      if (canRestart)
        AppleDarkControlTile(
          icon: Icons.restart_alt_rounded,
          label: '重启设备',
          onTap: () {
            widget.onClose();
            showRestartRemoteDevice(
                pi, widget.id, ffi.sessionId, ffi.dialogManager);
          },
        ),
    ];

    return AppleDarkGlassPanel(
      width: 304,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            '快捷工具',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: LinkDeskSessionPalette.inkTertiary,
              letterSpacing: 0.2,
              fontFamilyFallback: AppleText.fontFallback,
            ),
          ),
          const SizedBox(height: 8),

          // 2-column Apple Control Center grid
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = 6.0;
              final tileW = (constraints.maxWidth - gap) / 2;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: tiles
                    .map((t) => SizedBox(width: tileW, child: t))
                    .toList(),
              );
            },
          ),

          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Divider(height: 1, color: Colors.white.withOpacity(0.09)),
          ),

          // Floating toolbar opacity control (UU-inspired comfort detail)
          Obx(() {
            final op = LinkDeskToolbarPrefs.opacity.value;
            return Row(
              children: [
                const Icon(Icons.opacity_rounded,
                    size: 14, color: LinkDeskSessionPalette.inkSecondary),
                const SizedBox(width: 6),
                const Text(
                  '悬浮条透明度',
                  style: TextStyle(
                      fontSize: 12,
                      color: LinkDeskSessionPalette.inkSecondary),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      activeTrackColor: LinkDeskSessionPalette.accent,
                      inactiveTrackColor: Colors.white.withOpacity(0.14),
                      thumbColor: Colors.white,
                      thumbShape:
                          const RoundSliderThumbShape(enabledThumbRadius: 6),
                      overlayShape:
                          const RoundSliderOverlayShape(overlayRadius: 11),
                    ),
                    child: Slider(
                      value: op,
                      min: 0.55,
                      max: 1.0,
                      onChanged: LinkDeskToolbarPrefs.setOpacity,
                    ),
                  ),
                ),
                SizedBox(
                  width: 36,
                  child: Text(
                    '${(op * 100).round()}%',
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: LinkDeskSessionPalette.inkSoft,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            );
          }),

          // Collapsible subtle Advanced section (zero loss of native RustDesk features)
          const SizedBox(height: 4),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _showAdvanced = !_showAdvanced),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
              child: Row(
                children: [
                  const Text(
                    '更多高级操作',
                    style: TextStyle(
                        fontSize: 11.5,
                        color: LinkDeskSessionPalette.inkTertiary),
                  ),
                  const Spacer(),
                  Icon(
                    _showAdvanced
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: LinkDeskSessionPalette.inkTertiary,
                  ),
                ],
              ),
            ),
          ),
          if (_showAdvanced) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _buildAdvancedActions(),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildAdvancedActions() {
    final items = <Widget>[
      Obx(() {
        final hover = LinkDeskToolbarPrefs.hoverExpand.value;
        return _AdvancedPill(
          label: hover ? '✓ 悬停自动展开' : '仅点击展开悬浮条',
          active: hover,
          onTap: () => LinkDeskToolbarPrefs.setHoverExpand(!hover),
        );
      }),
      Obx(() {
        final confirm = LinkDeskToolbarPrefs.confirmDisconnect.value;
        return _AdvancedPill(
          label: confirm ? '✓ 断开前确认' : '直接断开不提示',
          active: confirm,
          onTap: () => LinkDeskToolbarPrefs.setConfirmDisconnect(!confirm),
        );
      }),
    ];
    if (ffi.ffiModel.keyboard && !ffi.ffiModel.isPeerAndroid) {
      if (!ffi.ffiModel.viewOnly &&
          bind.mainGetBuildinOption(key: kOptionHideToolbarOsPassword) != 'Y') {
        items.add(_AdvancedPill(
          label: _savedOsPassword.isNotEmpty ? '修改锁屏密码' : '设置锁屏密码',
          active: _savedOsPassword.isNotEmpty && _autoUnlockEnabled,
          onTap: () {
            final rootContext =
                Navigator.of(context, rootNavigator: true).context;
            widget.onClose();
            unawaited(Future.microtask(() =>
                _openOsPasswordDialog(rootContext, allowUnlockNow: true)));
          },
        ));
      }
      items.add(_AdvancedPill(
        label: _lockAfterEnd ? '✓ 断开后自动锁屏' : '断开后自动锁屏',
        active: _lockAfterEnd,
        onTap: () async {
          await bind.sessionToggleOption(
              sessionId: ffi.sessionId, value: 'lock-after-session-end');
          if (mounted) setState(() {});
        },
      ));
    }
    if (isDesktop &&
        bind.mainGetBuildinOption(key: kOptionHideToolbarTcpTunneling) != 'Y' &&
        !isTcpTunnelingMenuHidden()) {
      items.add(_AdvancedPill(
        label: 'TCP 端口转发',
        onTap: () => _connectWithToken(isTcpTunneling: true),
      ));
    }
    if (ffi.ffiModel.keyboard &&
        perms['keyboard'] != false &&
        ffi.elevationModel.showRequestMenu) {
      items.add(_AdvancedPill(
        label: '请求管理员提权',
        onTap: () {
          widget.onClose();
          showRequestElevationDialog(ffi.sessionId, ffi.dialogManager);
        },
      ));
    }
    if (isDesktop &&
        ffi.ffiModel.keyboard &&
        pi.platform != kPeerPlatformAndroid &&
        versionCmp(pi.version, '1.2.0') >= 0 &&
        bind.mainGetBuildinOption(key: kOptionHideToolbarSwitchSides) != 'Y' &&
        bind.peerGetSessionsCount(id: widget.id, connType: ffi.connType.index) ==
            1) {
      items.add(_AdvancedPill(
        label: '切换控制方',
        onTap: () {
          widget.onClose();
          showConfirmSwitchSidesDialog(
              ffi.sessionId, widget.id, ffi.dialogManager);
        },
      ));
    }
    if (pi.platform == kPeerPlatformWindows &&
        ffi.ffiModel.keyboard &&
        perms['block_input'] != false) {
      items.add(Obx(() {
        final state = BlockInputState.find(widget.id);
        final blocked = state.value;
        return _AdvancedPill(
          label: blocked ? '恢复远端键鼠' : '禁用远端键鼠',
          active: blocked,
          onTap: () async {
            final nextBlock = !blocked;
            await bind.sessionToggleOption(
              sessionId: ffi.sessionId,
              value: '${nextBlock ? '' : 'un'}block-input',
            );
            showToast(nextBlock ? '已请求禁用远端键鼠' : '已请求恢复远端键鼠');
          },
        );
      }));
    }
    return items;
  }
}

class _AdvancedPill extends StatelessWidget {
  const _AdvancedPill({
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(7),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: active
              ? LinkDeskSessionPalette.accent.withOpacity(0.25)
              : Colors.white.withOpacity(0.08),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: active
                ? LinkDeskSessionPalette.accent.withOpacity(0.55)
                : Colors.white.withOpacity(0.09),
            width: 0.8,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            color: active
                ? LinkDeskSessionPalette.accentTint
                : LinkDeskSessionPalette.inkMuted,
            fontFamilyFallback: AppleText.fontFallback,
          ),
        ),
      ),
    );
  }
}
