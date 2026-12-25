import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';

import 'apple_theme.dart';
import 'session_popover_host.dart';
import 'session_safety_dialogs.dart';

/// Upstream RustDesk's `swap_modifier_key` rewrites `msg.chr()` via hardware
/// keycode lookup tables without checking `KeyboardMode::Map`. When
/// `allow_swap_key` is active in `legacy`/`translate` mode, printable ASCII
/// characters get corrupted while `ControlKey::Return` still passes through.
bool shouldDisableSwapKeyForMode(String targetMode, bool swapKeyActive) {
  return swapKeyActive && targetMode != kKeyMapMode;
}

/// Enabling `allow_swap_key` safely requires `KeyboardMode::Map`.
bool shouldSwitchToMapModeForSwapKey(String currentMode, bool enablingSwap) {
  return enablingSwap && currentMode != kKeyMapMode;
}

String formatInputSourceLabel(String rawSource) {
  if (rawSource == 'Input source 1') return '输入源 1（全局抓取）';
  if (rawSource == 'Input source 2') return '输入源 2（窗口兼容）';
  return rawSource;
}

/// Unified macOS Control-Center frosted popover for keyboard/mouse modes,
/// Windows <-> macOS comfort adaptation, and one-click remote system shortcuts.
class SessionInputPopover extends StatefulWidget {
  const SessionInputPopover({
    super.key,
    required this.id,
    required this.ffi,
    required this.onClose,
    this.onOptionChanged,
  });

  final String id;
  final FFI ffi;
  final VoidCallback onClose;
  final VoidCallback? onOptionChanged;

  @override
  State<SessionInputPopover> createState() => _SessionInputPopoverState();
}

class _SessionInputPopoverState extends State<SessionInputPopover> {
  String _keyboardMode = kKeyMapMode;
  List<({String key, String label})> _supportedModes = const [];
  String _inputSource = 'Input source 1';
  List<String> _supportedInputSources = const [];
  bool _showAdvanced = false;
  bool _loading = true;

  FFI get ffi => widget.ffi;
  PeerInfo get pi => ffi.ffiModel.pi;

  bool get _isCrossPlatformMac =>
      (!isMacOS && pi.platform == kPeerPlatformMacOS) ||
      (isMacOS && pi.platform != kPeerPlatformMacOS);

  bool get _swapCtrlCmd => bind.sessionGetToggleOptionSync(
        sessionId: ffi.sessionId,
        arg: 'allow_swap_key',
      );

  bool get _reverseWheel {
    var v = bind.sessionGetReverseMouseWheelSync(sessionId: ffi.sessionId) ?? '';
    if (v.isEmpty) {
      v = bind.mainGetUserDefaultOption(key: kKeyReverseMouseWheel);
    }
    return v == 'Y';
  }

  bool get _swapMouseButtons => bind.sessionGetToggleOptionSync(
        sessionId: ffi.sessionId,
        arg: kOptionSwapLeftRightMouse,
      );

  @override
  void initState() {
    super.initState();
    unawaited(_loadKeyboardModes());
  }

  Future<void> _loadKeyboardModes() async {
    try {
      final mode = await bind.sessionGetKeyboardMode(sessionId: ffi.sessionId) ??
          kKeyLegacyMode;
      final modes = <({String key, String label})>[];
      final all = const [
        (key: kKeyMapMode, label: '映射模式'),
        (key: kKeyLegacyMode, label: '传统模式'),
        (key: kKeyTranslateMode, label: '翻译模式'),
      ];
      for (final m in all) {
        if (!bind.sessionIsKeyboardModeSupported(
            sessionId: ffi.sessionId, mode: m.key)) {
          continue;
        }
        if (pi.isWayland && m.key != kKeyMapMode) continue;
        modes.add(m);
      }
      final sources = <String>[];
      try {
        final rawSources = bind.mainSupportedInputSource();
        if (rawSources.isNotEmpty) {
          final decoded = jsonDecode(rawSources) as List<dynamic>;
          for (final item in decoded) {
            if (item is List && item.isNotEmpty && item.first is String) {
              sources.add(item.first as String);
            }
          }
        }
      } catch (e) {
        debugPrint('[LinkDesk] read input sources failed: $e');
      }
      final currentSource = stateGlobal.getInputSource(force: true);

      if (!mounted) return;
      setState(() {
        _keyboardMode = mode;
        _supportedModes = modes;
        _inputSource = currentSource.isNotEmpty
            ? currentSource
            : (sources.isNotEmpty ? sources.first : 'Input source 1');
        _supportedInputSources = sources;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _setKeyboardMode(String targetMode) async {
    setState(() => _keyboardMode = targetMode);
    bool disabledSwap = false;
    if (shouldDisableSwapKeyForMode(targetMode, _swapCtrlCmd)) {
      await bind.sessionToggleOption(
          sessionId: ffi.sessionId, value: 'allow_swap_key');
      disabledSwap = true;
    }
    await bind.sessionSetKeyboardMode(
        sessionId: ffi.sessionId, value: targetMode);
    await ffi.inputModel.updateKeyboardMode();
    widget.onOptionChanged?.call();
    if (mounted) setState(() {});
    if (disabledSwap) {
      showToast('已切换键盘模式，并自动关闭 Ctrl ↔ ⌘ 互换（避免字符错乱）');
    }
  }

  Future<void> _toggleSwapCtrlCmd() async {
    final enabling = !_swapCtrlCmd;
    if (shouldSwitchToMapModeForSwapKey(_keyboardMode, enabling)) {
      _keyboardMode = kKeyMapMode;
      await bind.sessionSetKeyboardMode(
          sessionId: ffi.sessionId, value: kKeyMapMode);
      await ffi.inputModel.updateKeyboardMode();
    }
    await bind.sessionToggleOption(
        sessionId: ffi.sessionId, value: 'allow_swap_key');
    widget.onOptionChanged?.call();
    if (mounted) setState(() {});
  }

  Future<void> _setInputSource(String source) async {
    setState(() => _inputSource = source);
    await stateGlobal.setInputSource(ffi.sessionId, source);
    widget.onOptionChanged?.call();
    if (mounted) setState(() {});
    showToast('已切换：${formatInputSourceLabel(source)}');
  }

  Future<void> _toggleViewOnly(bool next) async {
    await bind.sessionToggleOption(
        sessionId: ffi.sessionId, value: kOptionToggleViewOnly);
    final viewOnly = await bind.sessionGetToggleOption(
            sessionId: ffi.sessionId, arg: kOptionToggleViewOnly) ??
        next;
    ffi.ffiModel.setViewOnly(widget.id, viewOnly);
    final showMy = await bind.sessionGetToggleOption(
            sessionId: ffi.sessionId, arg: kOptionToggleShowMyCursor) ??
        false;
    ffi.ffiModel.setShowMyCursor(showMy);
    widget.onOptionChanged?.call();
    if (mounted) setState(() {});
    showToast(viewOnly ? '已开启只读观看模式' : '已恢复控制权限');
  }

  Future<void> _openSafeTypeTextDialog() async {
    String initialText = '';
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      initialText = data?.text ?? '';
    } catch (e) {
      debugPrint('[LinkDesk] preload clipboard for safe text dialog failed: $e');
    }
    if (!mounted) return;
    final rootContext = Navigator.of(context, rootNavigator: true).context;
    widget.onClose();
    unawaited(Future.microtask(() async {
      if (!rootContext.mounted) return;
      await showLinkDeskSafeTypeTextDialog(
        rootContext,
        ffi: ffi,
        initialText: initialText,
      );
    }));
  }

  @override
  Widget build(BuildContext context) {
    final viewOnly = ffi.ffiModel.viewOnly;
    final canControl = ffi.ffiModel.keyboard && !viewOnly;
    final showRemoteCursorState = ShowRemoteCursorState.find(widget.id);
    final isWayland = isDesktop && isLinux && bind.mainCurrentIsWayland();
    final canRelativeMouse = isDesktop &&
        !isWeb &&
        !isWayland &&
        canControl &&
        ffi.inputModel.isRelativeMouseModeSupported;

    return AppleDarkGlassPanel(
      width: 296,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // 1. Everyday quick shortcuts & safe text input
          if (canControl) ...[
            _sectionTitle('快捷发送'),
            const SizedBox(height: 7),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: _buildPlatformShortcuts(),
            ),
            _divider(),
          ],

          // 2. High-frequency toggles (zero filler subtitles)
          if (versionCmp(pi.version, '1.2.0') >= 0 && ffi.ffiModel.keyboard)
            _toggleRow(
              title: '只读观看',
              value: viewOnly,
              onChanged: (v) => unawaited(_toggleViewOnly(v)),
            ),
          if (canControl)
            _toggleRow(
              title: '反转滚轮方向',
              value: _reverseWheel,
              onChanged: (v) async {
                await bind.sessionSetReverseMouseWheel(
                    sessionId: ffi.sessionId, value: v ? 'Y' : 'N');
                if (mounted) setState(() {});
              },
            ),

          // 3. Progressive disclosure for keyboard mode, input source, pointer tuning
          _divider(),
          InkWell(
            borderRadius: BorderRadius.circular(7),
            onTap: () => setState(() => _showAdvanced = !_showAdvanced),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
              child: Row(
                children: [
                  const Text(
                    '键鼠高级选项',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFB8B8BF),
                      fontFamilyFallback: AppleText.fontFallback,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    _showAdvanced
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: const Color(0xFF98989F),
                  ),
                ],
              ),
            ),
          ),

          if (_showAdvanced) ...[
            if (!_loading && _supportedModes.length > 1 && canControl) ...[
              const SizedBox(height: 8),
              _sectionTitle('键盘传输模式'),
              const SizedBox(height: 6),
              AppleDarkSegmentedControl<String>(
                selected: _keyboardMode,
                onChanged: (v) => unawaited(_setKeyboardMode(v)),
                items: _supportedModes
                    .map((m) => (value: m.key, label: m.label))
                    .toList(),
              ),
            ],
            if (!_loading &&
                _supportedInputSources.length > 1 &&
                canControl) ...[
              const SizedBox(height: 8),
              _sectionTitle('本地输入源'),
              const SizedBox(height: 6),
              AppleDarkSegmentedControl<String>(
                selected: _inputSource,
                onChanged: (v) => unawaited(_setInputSource(v)),
                items: _supportedInputSources
                    .map((s) => (value: s, label: formatInputSourceLabel(s)))
                    .toList(),
              ),
            ],
            const SizedBox(height: 6),
            if (_isCrossPlatformMac && canControl)
              _toggleRow(
                title: 'Ctrl ↔ Command 互换',
                value: _swapCtrlCmd,
                onChanged: (_) => unawaited(_toggleSwapCtrlCmd()),
              ),
            if (pi.platform != kPeerPlatformAndroid &&
                !ffi.canvasModel.cursorEmbedded &&
                !pi.isWayland)
              _toggleRow(
                title: '显示远端指针',
                value: showRemoteCursorState.value,
                enabled: canControl,
                onChanged: (_) async {
                  await bind.sessionToggleOption(
                      sessionId: ffi.sessionId, value: 'show-remote-cursor');
                  showRemoteCursorState.value = bind.sessionGetToggleOptionSync(
                      sessionId: ffi.sessionId, arg: 'show-remote-cursor');
                  if (mounted) setState(() {});
                },
              ),
            if (canRelativeMouse)
              _toggleRow(
                title: '相对鼠标（游戏）',
                value: ffi.inputModel.relativeMouseMode.value,
                onChanged: (v) {
                  final ok = ffi.inputModel.setRelativeMouseMode(v);
                  if (ok) {
                    widget.onClose();
                    showToast(v ? '已进入相对鼠标模式' : '已退出相对鼠标模式');
                  }
                  if (mounted) setState(() {});
                },
              ),
            if (canControl)
              _toggleRow(
                title: '交换鼠标左右键',
                value: _swapMouseButtons,
                onChanged: (_) async {
                  await bind.sessionToggleOption(
                      sessionId: ffi.sessionId,
                      value: kOptionSwapLeftRightMouse);
                  if (mounted) setState(() {});
                },
              ),
            if (isDesktop && canControl) ...[
              const SizedBox(height: 6),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  widget.onClose();
                  trackpadSpeedDialog(ffi.sessionId, ffi);
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.06),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.touch_app_outlined,
                          size: 14.5, color: Color(0xFFD1D1D6)),
                      SizedBox(width: 7),
                      Text(
                        '触控板速度…',
                        style:
                            TextStyle(fontSize: 12, color: Color(0xFFE5E5EA)),
                      ),
                      Spacer(),
                      Icon(Icons.chevron_right_rounded,
                          size: 15, color: Color(0xFF8E8E93)),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  List<Widget> _buildPlatformShortcuts() {
    final chips = <Widget>[];
    if (pi.platform == kPeerPlatformMacOS) {
      chips.addAll([
        _ShortcutChip(
          label: '⌘ Space 聚焦',
          onTap: () async {
            await sendLinkDeskRemoteShortcut(ffi,
                name: 'VK_SPACE', command: true);
            widget.onClose();
          },
        ),
        _ShortcutChip(
          label: '⌘ Tab 切应用',
          onTap: () async {
            await sendLinkDeskRemoteShortcut(ffi,
                name: 'VK_TAB', command: true);
            widget.onClose();
          },
        ),
        _ShortcutChip(
          label: '⌥⌘ Esc 强制退出',
          onTap: () async {
            await sendLinkDeskRemoteShortcut(ffi,
                name: 'VK_ESCAPE', alt: true, command: true);
            widget.onClose();
          },
        ),
      ]);
    } else if (pi.platform == kPeerPlatformWindows) {
      if (pi.sasEnabled) {
        chips.add(_ShortcutChip(
          label: 'Ctrl+Alt+Del',
          onTap: () {
            bind.sessionCtrlAltDel(sessionId: ffi.sessionId);
            widget.onClose();
          },
        ));
      }
      chips.addAll([
        _ShortcutChip(
          label: 'Win 键',
          onTap: () async {
            await sendLinkDeskRemoteShortcut(ffi, name: 'Meta');
            widget.onClose();
          },
        ),
        _ShortcutChip(
          label: '任务管理器',
          onTap: () async {
            await sendLinkDeskRemoteShortcut(ffi,
                name: 'VK_ESCAPE', ctrl: true, shift: true);
            widget.onClose();
          },
        ),
      ]);
    } else {
      chips.addAll([
        _ShortcutChip(
          label: 'Ctrl+Alt+Del',
          onTap: () {
            bind.sessionCtrlAltDel(sessionId: ffi.sessionId);
            widget.onClose();
          },
        ),
        _ShortcutChip(
          label: 'Super 键',
          onTap: () async {
            await sendLinkDeskRemoteShortcut(ffi, name: 'Meta');
            widget.onClose();
          },
        ),
      ]);
    }

    if (pi.platform != kPeerPlatformAndroid) {
      chips.add(_ShortcutChip(
        label: '安全键入文本…',
        onTap: () => unawaited(_openSafeTypeTextDialog()),
      ));
    }
    return chips;
  }

  Widget _toggleRow({
    required String title,
    String? subtitle,
    required bool value,
    bool enabled = true,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Opacity(
        opacity: enabled ? 1.0 : 0.45,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFF5F5F7),
                      fontFamilyFallback: AppleText.fontFallback,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Color(0xFF98989F),
                        fontFamilyFallback: AppleText.fontFallback,
                      ),
                    ),
                ],
              ),
            ),
            Transform.scale(
              scale: 0.76,
              child: CupertinoSwitch(
                value: value,
                activeColor: const Color(0xFF0A84FF),
                onChanged: enabled ? onChanged : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) => Text(
        text,
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: Color(0xFF98989F),
          letterSpacing: 0.2,
          fontFamilyFallback: AppleText.fontFallback,
        ),
      );

  Widget _divider() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Divider(height: 1, color: Colors.white.withOpacity(0.09)),
      );
}

class _ShortcutChip extends StatefulWidget {
  const _ShortcutChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  State<_ShortcutChip> createState() => _ShortcutChipState();
}

class _ShortcutChipState extends State<_ShortcutChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(_hovered ? 0.17 : 0.09),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: Colors.white.withOpacity(_hovered ? 0.22 : 0.10),
              width: 0.8,
            ),
          ),
          child: Text(
            widget.label,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: Color(0xFFF5F5F7),
              fontFamilyFallback: AppleText.fontFallback,
            ),
          ),
        ),
      ),
    );
  }
}
