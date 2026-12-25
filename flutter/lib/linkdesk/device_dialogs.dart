import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/consts.dart';

import 'apple_theme.dart';
import 'desktop_thumbnail_store.dart';
import 'smart_device_store.dart';

/// Opens the Add/Edit SmartDevice modal dialog (everyday single-address mode by
/// default, with collapsible multi-route acceleration & notes) and returns the
/// saved [SmartDevice] (or `null` if cancelled).
Future<SmartDevice?> showLinkDeskDeviceEditorDialog(
  BuildContext context, {
  SmartDevice? existing,
  String? prefillAddress,
}) {
  return showDialog<SmartDevice>(
    context: context,
    barrierColor: Colors.black.withOpacity(0.38),
    builder: (_) => _DeviceEditorDialog(
      existing: existing,
      prefillAddress: prefillAddress,
    ),
  );
}

class _DeviceEditorDialog extends StatefulWidget {
  const _DeviceEditorDialog({
    this.existing,
    this.prefillAddress,
  });

  final SmartDevice? existing;
  final String? prefillAddress;

  @override
  State<_DeviceEditorDialog> createState() => _DeviceEditorDialogState();
}

class _DeviceEditorDialogState extends State<_DeviceEditorDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _primaryCtrl;
  late final TextEditingController _lanCtrl;
  late final TextEditingController _tsCtrl;
  late final TextEditingController _idCtrl;
  late final TextEditingController _noteCtrl;
  late final TextEditingController _customGroupCtrl;
  late String _platform;
  late String _group;
  late bool _showAdvanced;
  bool _editingCustomGroup = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    var initLan = existing?.lanAddress ?? '';
    var initTs = existing?.tailscaleAddress ?? '';
    var initId = existing?.rustdeskId ?? '';

    if (existing == null &&
        widget.prefillAddress != null &&
        widget.prefillAddress!.trim().isNotEmpty) {
      final parsed =
          SmartRouteClassifier.parseShareCredentials(widget.prefillAddress!);
      if (parsed != null) {
        initLan = parsed.lanIp ?? '';
        initTs = parsed.tailscaleIp ?? '';
        initId = parsed.rustdeskId ?? '';
      } else {
        final cleaned =
            SmartRouteClassifier.normalizeInput(widget.prefillAddress!);
        final kind = SmartRouteClassifier.classifyAddress(cleaned);
        if (kind == SmartRouteKind.lan) {
          initLan = cleaned;
        } else if (kind == SmartRouteKind.tailscale) {
          initTs = cleaned;
        } else {
          initId = cleaned;
        }
      }
    }

    final initialPrimary = initId.isNotEmpty
        ? initId
        : (initLan.isNotEmpty ? initLan : initTs);
    final routeCount = [initLan, initTs, initId]
        .where((e) => e.trim().isNotEmpty)
        .length;

    _nameCtrl = TextEditingController(text: existing?.name ?? '');
    _primaryCtrl = TextEditingController(text: initialPrimary);
    _lanCtrl = TextEditingController(text: initLan);
    _tsCtrl = TextEditingController(text: initTs);
    _idCtrl = TextEditingController(text: initId);
    _noteCtrl = TextEditingController(text: existing?.note ?? '');
    _group = existing?.group.trim() ?? '';
    _customGroupCtrl = TextEditingController(
      text: _group.isNotEmpty && !SmartDeviceGroups.presets.contains(_group)
          ? _group
          : '',
    );
    _editingCustomGroup =
        _group.isNotEmpty && !SmartDeviceGroups.presets.contains(_group);
    _platform = existing?.platform ?? kPeerPlatformMacOS;
    // Expand advanced section automatically only when editing a multi-route or noted device.
    _showAdvanced =
        routeCount > 1 || (existing?.note.trim().isNotEmpty ?? false);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _primaryCtrl.dispose();
    _lanCtrl.dispose();
    _tsCtrl.dispose();
    _idCtrl.dispose();
    _noteCtrl.dispose();
    _customGroupCtrl.dispose();
    super.dispose();
  }

  void _onPrimaryChanged(String raw) {
    if (_errorMsg != null) {
      setState(() => _errorMsg = null);
    }
    final parsed = SmartRouteClassifier.parseShareCredentials(raw);
    if (parsed != null) {
      if (parsed.lanIp != null && parsed.lanIp!.isNotEmpty) {
        _lanCtrl.text = parsed.lanIp!;
      }
      if (parsed.tailscaleIp != null && parsed.tailscaleIp!.isNotEmpty) {
        _tsCtrl.text = parsed.tailscaleIp!;
      }
      if (parsed.rustdeskId != null && parsed.rustdeskId!.isNotEmpty) {
        _idCtrl.text = parsed.rustdeskId!;
      }
      final displayPrimary = parsed.rustdeskId ?? parsed.target;
      _primaryCtrl.value = TextEditingValue(
        text: displayPrimary,
        selection: TextSelection.collapsed(offset: displayPrimary.length),
      );
      if ([_lanCtrl.text, _tsCtrl.text, _idCtrl.text]
              .where((e) => e.trim().isNotEmpty)
              .length >
          1) {
        _showAdvanced = true;
      }
      setState(() {});
      return;
    }

    // Keep simple single-field mode synced into its classified route bucket.
    if (!_showAdvanced) {
      final cleaned = SmartRouteClassifier.normalizeInput(raw);
      if (cleaned.isEmpty) {
        _lanCtrl.clear();
        _tsCtrl.clear();
        _idCtrl.clear();
      } else {
        final kind = SmartRouteClassifier.classifyAddress(cleaned);
        _lanCtrl.text = kind == SmartRouteKind.lan ? cleaned : '';
        _tsCtrl.text = kind == SmartRouteKind.tailscale ? cleaned : '';
        _idCtrl.text = kind == SmartRouteKind.rustdeskId ? cleaned : '';
      }
    }
    setState(() {});
  }

  String? _primaryDetectedBadge() {
    final cleaned = SmartRouteClassifier.normalizeInput(_primaryCtrl.text);
    if (cleaned.isEmpty) return null;
    if (SmartRouteClassifier.isIpv4Target(cleaned)) {
      final kind = SmartRouteClassifier.classifyAddress(cleaned);
      return kind == SmartRouteKind.tailscale ? 'Tailscale' : '局域网直连';
    }
    if (SmartRouteClassifier.isRustDeskId(cleaned)) {
      return '设备号';
    }
    return null;
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    var lan = SmartRouteClassifier.normalizeInput(_lanCtrl.text);
    var ts = SmartRouteClassifier.normalizeInput(_tsCtrl.text);
    var rid = SmartRouteClassifier.normalizeInput(_idCtrl.text);

    // Ensure primary field input is always reflected even if pasted directly.
    final primaryRaw = _primaryCtrl.text.trim();
    if (!_showAdvanced && primaryRaw.isNotEmpty) {
      final cleaned = SmartRouteClassifier.normalizeInput(primaryRaw);
      final kind = SmartRouteClassifier.classifyAddress(cleaned);
      lan = kind == SmartRouteKind.lan ? cleaned : '';
      ts = kind == SmartRouteKind.tailscale ? cleaned : '';
      rid = kind == SmartRouteKind.rustdeskId ? cleaned : '';
    } else if (lan.isEmpty && ts.isEmpty && rid.isEmpty && primaryRaw.isNotEmpty) {
      final cleaned = SmartRouteClassifier.normalizeInput(primaryRaw);
      final kind = SmartRouteClassifier.classifyAddress(cleaned);
      if (kind == SmartRouteKind.lan) {
        lan = cleaned;
      } else if (kind == SmartRouteKind.tailscale) {
        ts = cleaned;
      } else {
        rid = cleaned;
      }
    }

    if (name.isEmpty) {
      setState(() => _errorMsg = '请填写设备名称');
      return;
    }
    if (lan.isEmpty && ts.isEmpty && rid.isEmpty) {
      setState(() => _errorMsg = '请填写设备号或连接地址');
      return;
    }
    if (lan.isNotEmpty && !SmartRouteClassifier.isIpv4Target(lan)) {
      setState(() => _errorMsg = '局域网 IP 格式有误（示例：192.168.1.20）');
      return;
    }
    if (ts.isNotEmpty && !SmartRouteClassifier.isIpv4Target(ts)) {
      setState(() => _errorMsg = 'Tailscale IP 格式有误（示例：100.64.0.20）');
      return;
    }

    final resolvedGroup =
        _editingCustomGroup ? _customGroupCtrl.text.trim() : _group.trim();
    final note = _noteCtrl.text.trim();
    final existing = widget.existing;
    final device = existing != null
        ? existing.copyWith(
            name: name,
            platform: _platform,
            lanAddress: lan,
            tailscaleAddress: ts,
            rustdeskId: rid,
            group: resolvedGroup,
            note: note,
          )
        : SmartDevice(
            uid: DateTime.now().microsecondsSinceEpoch.toString(),
            name: name,
            platform: _platform,
            lanAddress: lan,
            tailscaleAddress: ts,
            rustdeskId: rid,
            group: resolvedGroup,
            note: note,
          );
    Navigator.of(context).pop(device);
  }

  Widget _field(
    ApplePalette p,
    String label,
    TextEditingController ctrl,
    String hint, {
    bool mono = true,
    ValueChanged<String>? onChanged,
    Widget? trailingBadge,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label, style: AppleText.caption(p, size: 12.5)),
            if (trailingBadge != null) ...[
              const Spacer(),
              trailingBadge,
            ],
          ],
        ),
        const SizedBox(height: 6),
        TextField(
          controller: ctrl,
          style: mono
              ? AppleText.mono(p, size: 13.5)
              : AppleText.body(p, size: 14),
          onChanged: onChanged ??
              (_) {
                if (_errorMsg != null) {
                  setState(() => _errorMsg = null);
                }
              },
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: AppleText.caption(p, size: 12.5),
            filled: true,
            fillColor: p.controlFill,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppleRadius.sm),
              borderSide: BorderSide(color: p.hairline),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppleRadius.sm),
              borderSide: BorderSide(color: p.hairline),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppleRadius.sm),
              borderSide: BorderSide(color: p.accent, width: 1.4),
            ),
          ),
        ),
      ],
    );
  }

  Widget _groupChip(ApplePalette p, String label, {required bool selected, required VoidCallback onTap}) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppleRadius.pill),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? p.accentSoft : p.controlFill,
          borderRadius: BorderRadius.circular(AppleRadius.pill),
          border: Border.all(
            color: selected ? p.accent.withOpacity(0.45) : p.hairline,
            width: 0.8,
          ),
        ),
        child: Text(
          label,
          style: AppleText.caption(p, size: 12).copyWith(
            color: selected ? p.accent : p.inkSecondary,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final badge = _primaryDetectedBadge();

    return Dialog(
      backgroundColor: p.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppleRadius.lg),
        side: BorderSide(color: p.hairlineStrong),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.existing == null ? '添加设备' : '编辑设备',
                style: AppleText.title(p, size: 19),
              ),
              const SizedBox(height: 16),
              _field(p, '设备名称', _nameCtrl, '例如：家里的台式机、公司 Mac',
                  mono: false),
              const SizedBox(height: 14),
              if (!_showAdvanced) ...[
                _field(
                  p,
                  '设备号或连接地址',
                  _primaryCtrl,
                  '输入对方设备号（如 102345678）或局域网 IP',
                  onChanged: _onPrimaryChanged,
                  trailingBadge: badge == null
                      ? null
                      : Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: p.accentSoft,
                            borderRadius:
                                BorderRadius.circular(AppleRadius.pill),
                          ),
                          child: Text(
                            badge,
                            style: AppleText.caption(p, size: 11).copyWith(
                              color: p.accent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                ),
                const SizedBox(height: 14),
              ],
              Text('系统类型', style: AppleText.caption(p, size: 12.5)),
              const SizedBox(height: 6),
              AppleSegmentedControl<String>(
                selected: _platform,
                onChanged: (v) => setState(() => _platform = v),
                items: const [
                  (value: kPeerPlatformMacOS, label: 'macOS'),
                  (value: kPeerPlatformWindows, label: 'Windows'),
                  (value: kPeerPlatformLinux, label: 'Linux'),
                ],
              ),
              const SizedBox(height: 14),
              Text('设备分组（可选）', style: AppleText.caption(p, size: 12.5)),
              const SizedBox(height: 7),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _groupChip(
                    p,
                    '不分组',
                    selected: !_editingCustomGroup && _group.isEmpty,
                    onTap: () => setState(() {
                      _editingCustomGroup = false;
                      _group = '';
                    }),
                  ),
                  for (final preset in SmartDeviceGroups.presets)
                    _groupChip(
                      p,
                      preset,
                      selected: !_editingCustomGroup && _group == preset,
                      onTap: () => setState(() {
                        _editingCustomGroup = false;
                        _group = preset;
                      }),
                    ),
                  _groupChip(
                    p,
                    '自定义…',
                    selected: _editingCustomGroup,
                    onTap: () => setState(() => _editingCustomGroup = true),
                  ),
                ],
              ),
              if (_editingCustomGroup) ...[
                const SizedBox(height: 8),
                _field(p, '自定义分组名称', _customGroupCtrl, '例如：设计工作站、父母电脑',
                    mono: false),
              ],
              const SizedBox(height: 14),
              InkWell(
                borderRadius: BorderRadius.circular(AppleRadius.sm),
                onTap: () => setState(() => _showAdvanced = !_showAdvanced),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        size: 14.5,
                        color: p.inkSecondary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '高级选项（多线路直连加速与备注）',
                        style: AppleText.caption(p, size: 12.5).copyWith(
                          color: p.inkSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const Spacer(),
                      Icon(
                        _showAdvanced
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color: p.inkTertiary,
                      ),
                    ],
                  ),
                ),
              ),
              if (_showAdvanced) ...[
                const SizedBox(height: 10),
                _field(p, '局域网 IP（同网优先直连）', _lanCtrl, '192.168.1.20'),
                const SizedBox(height: 10),
                _field(p, 'Tailscale IP（异地直连）', _tsCtrl, '100.64.0.20'),
                const SizedBox(height: 10),
                _field(p, '设备 ID（通用通道）', _idCtrl, '102345678'),
                const SizedBox(height: 10),
                _field(p, '备注（可选）', _noteCtrl, '例如：书房主机，晚上常开',
                    mono: false),
              ],
              const SizedBox(height: 10),
              if (_errorMsg != null)
                Text(
                  _errorMsg!,
                  style: AppleText.caption(p, size: 12.5)
                      .copyWith(color: p.red),
                )
              else
                Text(
                  _showAdvanced
                      ? '填写多个地址时，连接将自动按 局域网 → Tailscale → 设备 ID 择优。'
                      : '只需填写对方设备号即可连接，也可粘贴对方的协助分享文案自动识别。',
                  style: AppleText.caption(p, size: 12),
                ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  AppleButton(
                    label: '取消',
                    style: AppleButtonStyle.subtle,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  AppleButton(
                    label: '保存',
                    style: AppleButtonStyle.primary,
                    onPressed: _submit,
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

/// Opens a compact native-density device cover selector (3 single-line choices,
/// zero verbose filler copy) and invokes [onSelected] with the updated device.
Future<void> showLinkDeskCoverPickerDialog(
  BuildContext context, {
  required SmartDevice device,
  required Future<void> Function(SmartDevice updated) onSelected,
  Future<String?> Function()? pickImagePath,
}) async {
  final p = ApplePalette.of(context);
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withOpacity(0.28),
    builder: (ctx) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 248),
        child: Material(
          key: const Key('linkdesk_cover_picker_card'),
          color: p.card,
          elevation: 8,
          shadowColor: Colors.black.withOpacity(0.18),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppleRadius.md),
            side: BorderSide(color: p.hairlineStrong),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
                  child: Text(
                    '更换封面',
                    style:
                        AppleText.body(p, size: 13, weight: FontWeight.w600),
                  ),
                ),
                _CoverOptionTile(
                  icon: Icons.wallpaper_rounded,
                  title: '系统默认壁纸',
                  selected:
                      device.coverMode == SmartDeviceCoverMode.osWallpaper,
                  onTap: () {
                    Navigator.of(ctx).pop();
                    unawaited(onSelected(device.copyWith(
                      coverMode: SmartDeviceCoverMode.osWallpaper,
                    )));
                    DesktopThumbnailStore.notifyChanged();
                  },
                ),
                const SizedBox(height: 3),
                _CoverOptionTile(
                  icon: Icons.photo_outlined,
                  title: '选择本地图片…',
                  selected:
                      device.coverMode == SmartDeviceCoverMode.customImage,
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    String? filePath;
                    if (pickImagePath != null) {
                      filePath = await pickImagePath();
                    } else {
                      final picked = await FilePicker.platform.pickFiles(
                        type: FileType.image,
                        allowMultiple: false,
                      );
                      filePath = picked?.files.single.path;
                    }
                    if (filePath != null && filePath.isNotEmpty) {
                      await onSelected(device.copyWith(
                        coverMode: SmartDeviceCoverMode.customImage,
                        customCoverPath: filePath,
                      ));
                      DesktopThumbnailStore.notifyChanged();
                    }
                  },
                ),
                const SizedBox(height: 3),
                _CoverOptionTile(
                  icon: Icons.screenshot_monitor_rounded,
                  title: '自动截取远控画面',
                  selected:
                      device.coverMode == SmartDeviceCoverMode.liveCapture,
                  onTap: () {
                    Navigator.of(ctx).pop();
                    unawaited(onSelected(device.copyWith(
                      coverMode: SmartDeviceCoverMode.liveCapture,
                    )));
                    DesktopThumbnailStore.notifyChanged();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Exports the saved device book to a user-chosen `.json` backup file.
/// Returns the written file path, or `null` when cancelled.
Future<String?> exportSmartDevicesBackupFile(SmartDeviceStore store) async {
  final now = DateTime.now();
  final stamp =
      '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
  final savePath = await FilePicker.platform.saveFile(
    dialogTitle: '导出设备列表备份',
    fileName: 'gdesk-devices-$stamp.json',
    type: FileType.custom,
    allowedExtensions: const ['json'],
  );
  if (savePath == null || savePath.trim().isEmpty) return null;
  final outPath =
      savePath.toLowerCase().endsWith('.json') ? savePath : '$savePath.json';
  await File(outPath).writeAsString(store.exportBackupJson(), flush: true);
  return outPath;
}

/// Picks a `.json` backup file and imports devices into [store].
/// Returns `null` when the user cancels picking.
Future<SmartDeviceBackupImportResult?> importSmartDevicesBackupFile(
  BuildContext context,
  SmartDeviceStore store,
) async {
  final picked = await FilePicker.platform.pickFiles(
    dialogTitle: '选择 Gdesk 设备备份文件',
    type: FileType.custom,
    allowedExtensions: const ['json'],
    allowMultiple: false,
  );
  final path = picked?.files.single.path;
  if (path == null || path.trim().isEmpty) return null;
  final raw = await File(path).readAsString();
  if (!context.mounted) return null;

  var overwrite = false;
  if (store.devices.isNotEmpty) {
    final choice = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withOpacity(0.35),
      builder: (ctx) {
        final p = ApplePalette.of(ctx);
        return Dialog(
          backgroundColor: p.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppleRadius.lg),
            side: BorderSide(color: p.hairlineStrong),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('遇到重复设备时如何处理？',
                      style: AppleText.title(p, size: 17)),
                  const SizedBox(height: 8),
                  Text(
                    '仅同步设备列表与连接偏好，不会影响远端电脑或本地已存密码。',
                    style: AppleText.caption(p, size: 13),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      AppleButton(
                        label: '覆盖更新',
                        style: AppleButtonStyle.secondary,
                        onPressed: () => Navigator.of(ctx).pop(true),
                      ),
                      const SizedBox(width: 8),
                      AppleButton(
                        label: '保留现有（推荐）',
                        style: AppleButtonStyle.primary,
                        onPressed: () => Navigator.of(ctx).pop(false),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (choice == null) return null;
    overwrite = choice;
  }

  return store.importBackupJson(raw, overwriteExisting: overwrite);
}

/// Opens the remove-device confirmation dialog and returns `true` when confirmed.
Future<bool> showLinkDeskDeleteDeviceDialog(
  BuildContext context,
  SmartDevice device,
) async {
  final p = ApplePalette.of(context);
  final ok = await showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withOpacity(0.35),
    builder: (ctx) => Dialog(
      backgroundColor: p.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppleRadius.lg),
        side: BorderSide(color: p.hairlineStrong),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('移除设备', style: AppleText.title(p, size: 18)),
              const SizedBox(height: 8),
              Text(
                '将「${device.name}」从我的设备中移除？仅删除本地记录，不影响远程电脑。',
                style: AppleText.caption(p, size: 13.5),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  AppleButton(
                    label: '取消',
                    style: AppleButtonStyle.subtle,
                    onPressed: () => Navigator.of(ctx).pop(false),
                  ),
                  const SizedBox(width: 8),
                  AppleButton(
                    label: '移除',
                    style: AppleButtonStyle.danger,
                    onPressed: () => Navigator.of(ctx).pop(true),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
  return ok == true;
}

class LinkDeskOsPasswordResult {
  const LinkDeskOsPasswordResult({
    required this.password,
    required this.autoUnlock,
    this.clear = false,
    this.unlockNow = false,
  });

  final String password;
  final bool autoUnlock;
  final bool clear;
  final bool unlockNow;
}

/// Opens a clean modal dialog to configure a device's system lock-screen
/// password and auto-unlock preference (stored encrypted in RustDesk peer
/// config under `os-password` / `auto-login`).
Future<LinkDeskOsPasswordResult?> showLinkDeskOsPasswordDialog(
  BuildContext context, {
  required String deviceName,
  String initialPassword = '',
  bool initialAutoUnlock = true,
  bool allowUnlockNow = false,
}) {
  return showDialog<LinkDeskOsPasswordResult>(
    context: context,
    barrierColor: Colors.black.withOpacity(0.40),
    builder: (_) => _OsPasswordDialog(
      deviceName: deviceName,
      initialPassword: initialPassword,
      initialAutoUnlock: initialAutoUnlock,
      allowUnlockNow: allowUnlockNow,
    ),
  );
}

class _OsPasswordDialog extends StatefulWidget {
  const _OsPasswordDialog({
    required this.deviceName,
    required this.initialPassword,
    required this.initialAutoUnlock,
    required this.allowUnlockNow,
  });

  final String deviceName;
  final String initialPassword;
  final bool initialAutoUnlock;
  final bool allowUnlockNow;

  @override
  State<_OsPasswordDialog> createState() => _OsPasswordDialogState();
}

class _OsPasswordDialogState extends State<_OsPasswordDialog> {
  late final TextEditingController _pwdCtrl;
  late bool _autoUnlock;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _pwdCtrl = TextEditingController(text: widget.initialPassword);
    _autoUnlock = widget.initialAutoUnlock;
  }

  @override
  void dispose() {
    _pwdCtrl.dispose();
    super.dispose();
  }

  void _submit({bool unlockNow = false}) {
    final pwd = _pwdCtrl.text;
    if (pwd.isEmpty) return;
    Navigator.of(context).pop(LinkDeskOsPasswordResult(
      password: pwd,
      autoUnlock: _autoUnlock,
      unlockNow: unlockNow,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final hasSaved = widget.initialPassword.isNotEmpty;
    return Dialog(
      backgroundColor: p.cardSolid,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppleRadius.lg),
        side: BorderSide(color: p.hairlineStrong),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.lock_open_rounded, size: 18, color: p.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '系统锁屏密码 · ${widget.deviceName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppleText.title(p, size: 16),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '密码仅加密保存在本机配置中；开启自动解锁后，只有对方处于系统锁屏/登录界面时才会自动输入并回车解锁，不会误输入到已解锁桌面。',
                style: AppleText.caption(p, size: 12),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _pwdCtrl,
                obscureText: _obscure,
                autofocus: true,
                onSubmitted: (_) => _submit(unlockNow: widget.allowUnlockNow),
                style: AppleText.body(p, size: 13.5),
                decoration: InputDecoration(
                  hintText: '输入远端电脑的系统锁屏/登录密码',
                  hintStyle: AppleText.caption(p, size: 12.5),
                  filled: true,
                  fillColor: p.controlFill,
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  suffixIcon: IconButton(
                    iconSize: 17,
                    splashRadius: 16,
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      color: p.inkTertiary,
                    ),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppleRadius.sm),
                    borderSide: BorderSide(color: p.hairline),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppleRadius.sm),
                    borderSide: BorderSide(color: p.hairline),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppleRadius.sm),
                    borderSide: BorderSide(color: p.accent),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '远程连接后自动输入并解锁',
                      style: AppleText.body(p, size: 13),
                    ),
                  ),
                  Transform.scale(
                    scale: 0.80,
                    alignment: Alignment.centerRight,
                    child: CupertinoSwitch(
                      value: _autoUnlock,
                      activeColor: p.green,
                      onChanged: (v) => setState(() => _autoUnlock = v),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  if (hasSaved)
                    AppleButton(
                      label: '清除密码',
                      style: AppleButtonStyle.danger,
                      compact: true,
                      onPressed: () => Navigator.of(context).pop(
                        const LinkDeskOsPasswordResult(
                          password: '',
                          autoUnlock: false,
                          clear: true,
                        ),
                      ),
                    ),
                  const Spacer(),
                  AppleButton(
                    label: '取消',
                    style: AppleButtonStyle.subtle,
                    compact: true,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  if (widget.allowUnlockNow) ...[
                    AppleButton(
                      label: '仅保存',
                      style: AppleButtonStyle.secondary,
                      compact: true,
                      onPressed: () => _submit(unlockNow: false),
                    ),
                    const SizedBox(width: 8),
                    AppleButton(
                      label: '保存并解锁',
                      style: AppleButtonStyle.primary,
                      compact: true,
                      onPressed: () => _submit(unlockNow: true),
                    ),
                  ] else
                    AppleButton(
                      label: '保存',
                      style: AppleButtonStyle.primary,
                      compact: true,
                      onPressed: () => _submit(unlockNow: false),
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

class _CoverOptionTile extends StatelessWidget {
  const _CoverOptionTile({
    required this.icon,
    required this.title,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(AppleRadius.sm),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? p.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(AppleRadius.sm),
          border: Border.all(
            color: selected ? p.accent.withOpacity(0.35) : Colors.transparent,
            width: 0.8,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16.5, color: selected ? p.accent : p.inkSecondary),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                title,
                style: AppleText.body(
                  p,
                  size: 13,
                  weight: selected ? FontWeight.w500 : FontWeight.w400,
                ),
              ),
            ),
            if (selected) Icon(Icons.check_rounded, size: 16, color: p.accent),
          ],
        ),
      ),
    );
  }
}
