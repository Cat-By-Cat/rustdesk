import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart' hide Dialog;
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';

import 'apple_theme.dart';
import 'session_popover_host.dart';

/// Pure metadata helper summarizing text length, line count, and high-risk
/// traits (multi-line / long text) before injecting keystrokes into a remote peer.
class SafeTextInputSummary {
  const SafeTextInputSummary({
    required this.charCount,
    required this.lineCount,
    required this.hasNewlines,
    required this.isLong,
  });

  final int charCount;
  final int lineCount;
  final bool hasNewlines;
  final bool isLong;

  bool get needsCaution => hasNewlines || isLong;
}

SafeTextInputSummary summarizeSafeInputText(String text) {
  final hasNewlines = text.contains('\n') || text.contains('\r');
  final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lineCount = text.isEmpty ? 0 : normalized.split('\n').length;
  return SafeTextInputSummary(
    charCount: text.length,
    lineCount: lineCount,
    hasNewlines: hasNewlines,
    isLong: text.length > 200,
  );
}

/// Modifier keys released via Legacy-mode key-up to clear stuck macOS HID
/// modifier flags (`CGEventFlagControl | CGEventFlagCommand`) left behind by
/// RustDesk's simulated `Ctrl + Cmd + Q` lock-screen sequence.
const List<String> kMacOSLockModifierResetKeys = [
  'VK_CONTROL',
  'Meta',
  'VK_SHIFT',
  'VK_MENU',
];

/// Sends harmless zero-modifier `KeyboardMode::Legacy` key-up events to a
/// macOS peer so Enigo posts `CGEventFlagNull` to `CGEventTapLocation::HID`,
/// clearing stuck `Ctrl + Cmd` flags left by `lock-after-session-end` without
/// clicking the mouse or typing any characters.
Future<void> flushMacOSStuckLockModifiers(FFI ffi) async {
  if (ffi.ffiModel.pi.platform != kPeerPlatformMacOS) return;
  if (!ffi.ffiModel.keyboard || ffi.ffiModel.viewOnly) return;
  for (final keyName in kMacOSLockModifierResetKeys) {
    await bind.sessionInputKey(
      sessionId: ffi.sessionId,
      name: keyName,
      down: false,
      press: false,
      alt: false,
      ctrl: false,
      shift: false,
      command: false,
    );
  }
}

/// Safely sends user-confirmed text keystrokes strictly via `sessionInputString`
/// (plus an optional `VK_RETURN` press when explicitly opted in).
///
/// Crucially, this NEVER invokes RustDesk's `sessionInputOsPassword` /
/// `activate_os` path, so it never moves or clicks the remote mouse at `(3, 3)`
/// and never persists secrets to disk.
Future<void> sendSafeRemoteText(
  FFI ffi, {
  required String text,
  bool pressEnter = false,
}) async {
  if (text.isEmpty) return;
  await flushMacOSStuckLockModifiers(ffi);
  await bind.sessionInputString(sessionId: ffi.sessionId, value: text);
  if (pressEnter) {
    if (ffi.ffiModel.pi.platform == kPeerPlatformMacOS) {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    await bind.sessionInputKey(
      sessionId: ffi.sessionId,
      name: 'VK_RETURN',
      down: false,
      press: true,
      alt: false,
      ctrl: false,
      shift: false,
      command: false,
    );
  }
}

/// Opens a dark frosted dialog allowing the user to preview/edit text (or paste
/// from the local clipboard) and inject it safely as raw keystrokes into the
/// remote peer's currently focused input field — bypassing local IME quirks
/// without touching the remote mouse or saving passwords.
Future<void> showLinkDeskSafeTypeTextDialog(
  BuildContext context, {
  required FFI ffi,
  String initialText = '',
  Future<void> Function(String text, bool pressEnter)? onSendOverride,
}) async {
  LinkDeskPopoverState.isOpen.value = true;
  try {
    ffi.inputModel.enterOrLeave(false);
  } catch (e) {
    debugPrint('[LinkDesk] release input grab before safe text dialog failed: $e');
  }
  try {
    await showDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierColor: Colors.black.withOpacity(0.45),
      builder: (dialogCtx) => _SafeTypeTextDialog(
        initialText: initialText,
        onSend: (text, pressEnter) async {
          if (onSendOverride != null) {
            await onSendOverride(text, pressEnter);
          } else {
            await sendSafeRemoteText(ffi, text: text, pressEnter: pressEnter);
          }
        },
      ),
    );
  } finally {
    LinkDeskPopoverState.isOpen.value = false;
  }
}

class _SafeTypeTextDialog extends StatefulWidget {
  const _SafeTypeTextDialog({
    required this.initialText,
    required this.onSend,
  });

  final String initialText;
  final Future<void> Function(String text, bool pressEnter) onSend;

  @override
  State<_SafeTypeTextDialog> createState() => _SafeTypeTextDialogState();
}

class _SafeTypeTextDialogState extends State<_SafeTypeTextDialog> {
  late final TextEditingController _controller;
  bool _obscure = false;
  bool _pressEnter = false;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
    _controller.addListener(_onTextChanged);
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final clip = data?.text ?? '';
      if (clip.isEmpty) {
        showToast('本地剪贴板暂无纯文本');
        return;
      }
      if (!mounted) return;
      _controller.text = clip;
      _controller.selection = TextSelection.collapsed(offset: clip.length);
    } catch (e) {
      debugPrint('[LinkDesk] read clipboard failed: $e');
    }
  }

  Future<void> _submit() async {
    final text = _controller.text;
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.onSend(text, _pressEnter);
      if (mounted) Navigator.of(context).pop();
      showToast('已安全键入 ${text.length} 个字符');
    } catch (e) {
      debugPrint('[LinkDesk] safe remote text input failed: $e');
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = summarizeSafeInputText(_controller.text);
    final canSend = _controller.text.isNotEmpty && !_sending;

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: AppleDarkGlassPanel(
        width: 400,
        padding: const EdgeInsets.all(18),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.keyboard_alt_outlined,
                    size: 18,
                    color: LinkDeskSessionPalette.accentTint,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '安全键入文本',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: LinkDeskSessionPalette.inkPrimary,
                        fontFamilyFallback: AppleText.fontFallback,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _sending ? null : _pasteFromClipboard,
                    style: TextButton.styleFrom(
                      foregroundColor: LinkDeskSessionPalette.accentTint,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.content_paste_rounded, size: 13.5),
                    label: const Text(
                      '填入剪贴板',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontFamilyFallback: AppleText.fontFallback,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                '仅向远端当前已聚焦的输入框按字符键入（可绕过本地输入法），不会移动鼠标、不会保存内容。',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.4,
                  color: LinkDeskSessionPalette.inkTertiary,
                  fontFamilyFallback: AppleText.fontFallback,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _controller,
                autofocus: true,
                obscureText: _obscure,
                maxLines: _obscure ? 1 : 4,
                minLines: _obscure ? 1 : 2,
                style: const TextStyle(
                  fontSize: 13,
                  color: LinkDeskSessionPalette.inkPrimary,
                  fontFamilyFallback: AppleText.fontFallback,
                ),
                decoration: InputDecoration(
                  hintText: '输入或粘贴要键入远端的文本 / 密码…',
                  hintStyle: const TextStyle(
                    fontSize: 12.5,
                    color: LinkDeskSessionPalette.inkDim,
                  ),
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.07),
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 11, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide:
                        BorderSide(color: Colors.white.withOpacity(0.14)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide:
                        BorderSide(color: Colors.white.withOpacity(0.14)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(
                        color: LinkDeskSessionPalette.accent, width: 1.2),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    summary.charCount == 0
                        ? '尚未输入内容'
                        : '共 ${summary.charCount} 字符 · ${summary.lineCount} 行',
                    style: TextStyle(
                      fontSize: 11,
                      color: summary.needsCaution
                          ? LinkDeskSessionPalette.orange
                          : LinkDeskSessionPalette.inkTertiary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      fontFamilyFallback: AppleText.fontFallback,
                    ),
                  ),
                  if (summary.hasNewlines) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: LinkDeskSessionPalette.orange.withOpacity(0.18),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: const Text(
                        '含换行/回车',
                        style: TextStyle(
                          fontSize: 10,
                          color: LinkDeskSessionPalette.orange,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '掩码显示（输入密码时防窥）',
                      style: TextStyle(
                        fontSize: 12,
                        color: LinkDeskSessionPalette.inkSecondary,
                        fontFamilyFallback: AppleText.fontFallback,
                      ),
                    ),
                  ),
                  Transform.scale(
                    scale: 0.74,
                    child: CupertinoSwitch(
                      value: _obscure,
                      activeColor: LinkDeskSessionPalette.accent,
                      onChanged: (v) => setState(() => _obscure = v),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '键入后自动按一次回车（Enter）',
                      style: TextStyle(
                        fontSize: 12,
                        color: LinkDeskSessionPalette.inkSecondary,
                        fontFamilyFallback: AppleText.fontFallback,
                      ),
                    ),
                  ),
                  Transform.scale(
                    scale: 0.74,
                    child: CupertinoSwitch(
                      value: _pressEnter,
                      activeColor: LinkDeskSessionPalette.accent,
                      onChanged: (v) => setState(() => _pressEnter = v),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed:
                        _sending ? null : () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: LinkDeskSessionPalette.inkMuted,
                    ),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: canSend ? () => unawaited(_submit()) : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: LinkDeskSessionPalette.accent,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: Colors.white.withOpacity(0.10),
                      disabledForegroundColor: LinkDeskSessionPalette.inkDim,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: Text(_sending ? '发送中…' : '确认键入'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact dark frosted confirmation dialog for disruptive session actions
/// (e.g. locking the remote desktop or changing its display resolution).
Future<bool> showLinkDeskSessionConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  IconData icon = Icons.warning_amber_rounded,
  bool destructive = false,
}) async {
  LinkDeskPopoverState.isOpen.value = true;
  try {
    final result = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      barrierColor: Colors.black.withOpacity(0.45),
      builder: (dialogCtx) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: AppleDarkGlassPanel(
          width: 344,
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: destructive
                        ? LinkDeskSessionPalette.orange
                        : LinkDeskSessionPalette.accentTint,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: LinkDeskSessionPalette.inkPrimary,
                        fontFamilyFallback: AppleText.fontFallback,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                message,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: LinkDeskSessionPalette.inkSecondary,
                  fontFamilyFallback: AppleText.fontFallback,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogCtx).pop(false),
                    style: TextButton.styleFrom(
                      foregroundColor: LinkDeskSessionPalette.inkMuted,
                    ),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: () => Navigator.of(dialogCtx).pop(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: destructive
                          ? LinkDeskSessionPalette.orange
                          : LinkDeskSessionPalette.accent,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: Text(confirmLabel),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    return result == true;
  } finally {
    LinkDeskPopoverState.isOpen.value = false;
  }
}

/// Progressive first-time disconnect confirmation dialog with a persistent
/// "以后不再提示，直接断开" opt-out checkbox.
///
/// Follows Fluent 2 / Apple HIG destructive-action guidelines:
/// - Skips immediately when the user opted out (`confirmDisconnect == false`).
/// - Keeps "取消" as the safe non-destructive option and uses system red
///   explicitly for "断开连接".
Future<bool> showLinkDeskDisconnectConfirmDialog(
  BuildContext context, {
  String? deviceLabel,
  bool adaptToTheme = false,
}) async {
  if (!LinkDeskToolbarPrefs.confirmDisconnect.value) {
    return true;
  }
  LinkDeskPopoverState.isOpen.value = true;
  try {
    final result = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      barrierColor: Colors.black.withOpacity(adaptToTheme ? 0.34 : 0.45),
      builder: (dialogCtx) => _DisconnectConfirmDialog(
        deviceLabel: deviceLabel,
        adaptToTheme: adaptToTheme,
      ),
    );
    return result == true;
  } finally {
    LinkDeskPopoverState.isOpen.value = false;
  }
}

class _DisconnectConfirmDialog extends StatefulWidget {
  const _DisconnectConfirmDialog({
    this.deviceLabel,
    this.adaptToTheme = false,
  });

  final String? deviceLabel;
  final bool adaptToTheme;

  @override
  State<_DisconnectConfirmDialog> createState() =>
      _DisconnectConfirmDialogState();
}

class _DisconnectConfirmDialogState extends State<_DisconnectConfirmDialog> {
  bool _dontAskAgain = false;

  @override
  Widget build(BuildContext context) {
    final targetName = widget.deviceLabel?.trim() ?? '';
    final title = targetName.isNotEmpty
        ? '断开与「$targetName」的远控连接？'
        : '断开当前远控连接？';

    if (widget.adaptToTheme) {
      final p = ApplePalette.of(context);
      return Dialog(
        backgroundColor: p.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppleRadius.lg),
          side: BorderSide(color: p.hairlineStrong),
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.power_settings_new_rounded,
                      size: 18,
                      color: p.red,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppleText.body(
                          p,
                          size: 15,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '仅退出当前远控画面，远端电脑将继续运行。',
                  style: AppleText.caption(p, size: 12.5),
                ),
                const SizedBox(height: 12),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () =>
                      setState(() => _dontAskAgain = !_dontAskAgain),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: Checkbox(
                            value: _dontAskAgain,
                            onChanged: (v) =>
                                setState(() => _dontAskAgain = v == true),
                            side: BorderSide(
                                color: p.hairlineStrong, width: 1.2),
                            activeColor: p.accent,
                            checkColor: Colors.white,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '以后不再提示，直接断开',
                          style: AppleText.caption(p, size: 12),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    AppleButton(
                      label: '取消',
                      style: AppleButtonStyle.subtle,
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                    const SizedBox(width: 8),
                    AppleButton(
                      label: '断开连接',
                      style: AppleButtonStyle.danger,
                      onPressed: () {
                        if (_dontAskAgain) {
                          LinkDeskToolbarPrefs.setConfirmDisconnect(false);
                        }
                        Navigator.of(context).pop(true);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: AppleDarkGlassPanel(
        width: 344,
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.power_settings_new_rounded,
                  size: 18,
                  color: LinkDeskSessionPalette.red,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: LinkDeskSessionPalette.inkPrimary,
                      fontFamilyFallback: AppleText.fontFallback,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              '仅退出当前远控画面，远端电脑将继续运行。',
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: LinkDeskSessionPalette.inkSecondary,
                fontFamilyFallback: AppleText.fontFallback,
              ),
            ),
            const SizedBox(height: 12),
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => setState(() => _dontAskAgain = !_dontAskAgain),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: Checkbox(
                        value: _dontAskAgain,
                        onChanged: (v) =>
                            setState(() => _dontAskAgain = v == true),
                        side: BorderSide(
                            color: Colors.white.withOpacity(0.35), width: 1.1),
                        activeColor: LinkDeskSessionPalette.accent,
                        checkColor: Colors.white,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      '以后不再提示，直接断开',
                      style: TextStyle(
                        fontSize: 12,
                        color: LinkDeskSessionPalette.inkMuted,
                        fontFamilyFallback: AppleText.fontFallback,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  autofocus: true,
                  onPressed: () => Navigator.of(context).pop(false),
                  style: TextButton.styleFrom(
                    foregroundColor: LinkDeskSessionPalette.inkPrimary,
                    backgroundColor: Colors.white.withOpacity(0.08),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: () {
                    if (_dontAskAgain) {
                      LinkDeskToolbarPrefs.setConfirmDisconnect(false);
                    }
                    Navigator.of(context).pop(true);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: LinkDeskSessionPalette.red,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text('断开连接'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
