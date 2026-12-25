import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/common/widgets/toolbar.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/utils/scale.dart';
import 'package:get/get.dart';

import 'apple_theme.dart';
import 'remote_session_chrome.dart';
import 'session_display_controls.dart';
import 'session_safety_dialogs.dart';

/// Unified macOS Control-Center frosted popover for ALL display, scale,
/// quality/FPS, codec/4:4:4, resolution, multi-screen, and virtual display
/// settings — replacing 4 levels of nested Material submenus.
class SessionDisplayPopover extends StatefulWidget {
  const SessionDisplayPopover({
    super.key,
    required this.id,
    required this.ffi,
    required this.onClose,
  });

  final String id;
  final FFI ffi;
  final VoidCallback onClose;

  @override
  State<SessionDisplayPopover> createState() => _SessionDisplayPopoverState();
}

class _SessionDisplayPopoverState extends State<SessionDisplayPopover> {
  String _viewStyle = kRemoteViewStyleAdaptive;
  String _scrollStyle = kRemoteScrollStyleBar;
  int _customScalePercent = 100;
  String _imageQuality = kRemoteImageQualityBest;
  int _customQuality = kDefaultQuality.toInt();
  int _customFps = kDefaultFps.toInt();
  bool _canSetFps = true;
  bool _canSetMoreQuality = true;
  bool _trueColor444 = false;
  String _codecPref = 'auto';
  List<String> _availableCodecs = const ['auto', 'vp9'];
  Resolution? _localResolution;
  int _localMonitorCount = 1;
  bool _showAdvanced = false;
  bool _loading = true;

  FFI get ffi => widget.ffi;
  PeerInfo get pi => ffi.ffiModel.pi;

  @override
  void initState() {
    super.initState();
    unawaited(_loadState());
  }

  Future<void> _loadState() async {
    final sid = ffi.sessionId;
    try {
      final results = await Future.wait([
        bind.sessionGetViewStyle(sessionId: sid),
        bind.sessionGetScrollStyle(sessionId: sid),
        bind.sessionGetImageQuality(sessionId: sid),
        bind.sessionGetOption(sessionId: sid, arg: 'custom-fps'),
        bind.sessionGetOption(sessionId: sid, arg: kOptionCodecPreference),
        bind.sessionAlternativeCodecs(sessionId: sid),
      ]);
      final customScale = await getSessionCustomScalePercent(sid);
      final customQualityRaw =
          await bind.sessionGetCustomImageQuality(sessionId: sid);
      final isPublic = await bind.mainIsUsingPublicServer();
      bool isDirect = false;
      try {
        isDirect = ConnectionTypeState.find(widget.id).direct.value ==
            ConnectionType.strDirect;
      } catch (e) {
        debugPrint('[LinkDesk] read connection type failed: $e');
      }
      final canFps =
          !(isPublic && !isDirect) && versionCmp(pi.version, '1.2.0') >= 0;
      final canMoreQ =
          !(isPublic && !isDirect) && versionCmp(pi.version, '1.2.2') >= 0;

      final altRaw = results[5] ?? '';
      final codecs = <String>['auto'];
      try {
        final decoded = jsonDecode(altRaw) as Map<String, dynamic>;
        if (decoded['h265'] == true) codecs.add('h265');
        if (decoded['h264'] == true) codecs.add('h264');
        if (decoded['av1'] == true) codecs.add('av1');
        codecs.add('vp9');
        if (decoded['vp8'] == true) codecs.add('vp8');
      } catch (_) {
        codecs.add('vp9');
      }

      Resolution? localRes;
      try {
        final mainDisp = bind.mainGetMainDisplay();
        if (mainDisp.isNotEmpty) {
          final map = jsonDecode(mainDisp) as Map<String, dynamic>;
          if (map['w'] is int && map['h'] is int) {
            localRes = Resolution(map['w'] as int, map['h'] as int);
          }
        }
      } catch (e) {
        debugPrint('[LinkDesk] read main display resolution failed: $e');
      }

      var localMonitors = 1;
      if (isDesktop) {
        try {
          final rects = await getScreenRectList();
          if (rects.isNotEmpty) {
            localMonitors = rects.length;
          }
        } catch (e) {
          debugPrint('[LinkDesk] read local screen count failed: $e');
        }
      }

      final fpsParsed = int.tryParse(results[3] ?? '') ?? kDefaultFps.toInt();
      final qParsed = (customQualityRaw != null && customQualityRaw.isNotEmpty)
          ? customQualityRaw[0]
          : kDefaultQuality.toInt();

      if (!mounted) return;
      setState(() {
        _viewStyle = results[0]?.isNotEmpty == true
            ? results[0]!
            : kRemoteViewStyleAdaptive;
        _scrollStyle = results[1]?.isNotEmpty == true
            ? results[1]!
            : kRemoteScrollStyleBar;
        _imageQuality = results[2]?.isNotEmpty == true
            ? results[2]!
            : kRemoteImageQualityBest;
        _customScalePercent = customScale;
        _customFps = fpsParsed.clamp(kMinFps.toInt(), kMaxFps.toInt());
        _customQuality = qParsed.clamp(
            kMinQuality.toInt(),
            (canMoreQ ? kMaxMoreQuality : kMaxQuality).toInt());
        _canSetFps = canFps;
        _canSetMoreQuality = canMoreQ;
        _codecPref =
            results[4]?.isNotEmpty == true ? results[4]! : 'auto';
        _availableCodecs = codecs;
        _trueColor444 =
            bind.sessionGetToggleOptionSync(sessionId: sid, arg: kOptionI444);
        _localResolution = localRes;
        _localMonitorCount = localMonitors;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _codecLabel(String key) {
    switch (key) {
      case 'auto':
        final live = ffi.qualityMonitorModel.data.codecFormat;
        return (live != null && live.isNotEmpty && _codecPref == 'auto')
            ? '自动 ($live)'
            : '自动';
      case 'h265':
        return 'H.265';
      case 'h264':
        return 'H.264';
      case 'av1':
        return 'AV1';
      case 'vp9':
        return 'VP9';
      case 'vp8':
        return 'VP8';
      default:
        return key.toUpperCase();
    }
  }

  Future<void> _selectQualityMode(String mode) async {
    setState(() => _imageQuality = mode);
    if (mode == kRemoteImageQualityBest) {
      await applySessionPreset(ffi, SessionPreset.officeClear);
      setState(() {
        _customFps = 60;
        _trueColor444 = bind.sessionGetToggleOptionSync(
            sessionId: ffi.sessionId, arg: kOptionI444);
      });
      showToast('已切换：清晰办公');
    } else if (mode == kRemoteImageQualityBalanced) {
      await applySessionPreset(ffi, SessionPreset.smoothHighFps);
      setState(() {
        _customFps = 120;
        _trueColor444 = bind.sessionGetToggleOptionSync(
            sessionId: ffi.sessionId, arg: kOptionI444);
      });
      showToast('已切换：流畅高帧');
    } else if (mode == kRemoteImageQualityLow) {
      await applySessionPreset(ffi, SessionPreset.lowLatency);
      setState(() {
        _customFps = 30;
        _trueColor444 = bind.sessionGetToggleOptionSync(
            sessionId: ffi.sessionId, arg: kOptionI444);
      });
      showToast('已切换：极速省流');
    } else {
      await bind.sessionSetImageQuality(
        sessionId: ffi.sessionId,
        value: kRemoteImageQualityCustom,
      );
      await bind.sessionSetCustomImageQuality(
        sessionId: ffi.sessionId,
        value: _customQuality,
      );
      if (_canSetFps) {
        await bind.sessionSetCustomFps(
          sessionId: ffi.sessionId,
          fps: _customFps,
        );
      }
    }
  }

  Future<void> _setViewStyle(String style) async {
    setState(() => _viewStyle = style);
    await bind.sessionSetViewStyle(sessionId: ffi.sessionId, value: style);
    if (style != kRemoteViewStyleAdaptive &&
        _scrollStyle == kRemoteScrollStyleAuto) {
      _scrollStyle = kRemoteScrollStyleBar;
      await bind.sessionSetScrollStyle(
        sessionId: ffi.sessionId,
        value: kRemoteScrollStyleBar,
      );
      ffi.canvasModel.updateScrollStyle();
    }
    await ffi.canvasModel.updateViewStyle();
  }

  Future<void> _setCustomScale(int percent) async {
    final clamped = clampCustomScalePercent(percent);
    setState(() {
      _customScalePercent = clamped;
      _viewStyle = kRemoteViewStyleCustom;
    });
    await bind.sessionSetFlutterOption(
      sessionId: ffi.sessionId,
      k: kCustomScalePercentKey,
      v: clamped.toString(),
    );
    await bind.sessionSetViewStyle(
      sessionId: ffi.sessionId,
      value: kRemoteViewStyleCustom,
    );
    await ffi.canvasModel.updateViewStyle();
  }

  Future<void> _setScrollStyle(String scroll) async {
    setState(() => _scrollStyle = scroll);
    await bind.sessionSetScrollStyle(sessionId: ffi.sessionId, value: scroll);
    ffi.canvasModel.updateScrollStyle();
  }

  Future<void> _setCodec(String codec) async {
    setState(() => _codecPref = codec);
    await bind.sessionPeerOption(
      sessionId: ffi.sessionId,
      name: kOptionCodecPreference,
      value: codec,
    );
    bind.sessionChangePreferCodec(sessionId: ffi.sessionId);
    showToast('编码器偏好：${_codecLabel(codec)}');
  }

  Future<void> _toggleTrueColor() async {
    await bind.sessionToggleOption(
      sessionId: ffi.sessionId,
      value: kOptionI444,
    );
    bind.sessionChangePreferCodec(sessionId: ffi.sessionId);
    setState(() {
      _trueColor444 = bind.sessionGetToggleOptionSync(
        sessionId: ffi.sessionId,
        arg: kOptionI444,
      );
    });
    showToast(_trueColor444 ? '已开启真彩 4:4:4' : '已关闭真彩 4:4:4');
  }

  Future<void> _changeResolution(
    int w,
    int h, {
    bool isRestoreOriginal = false,
  }) async {
    if (pi.currentDisplay == kAllDisplayValue) return;
    if (!isRestoreOriginal) {
      final rootContext = Navigator.of(context, rootNavigator: true).context;
      widget.onClose();
      unawaited(Future.microtask(() async {
        if (!rootContext.mounted) return;
        final confirmed = await showLinkDeskSessionConfirmDialog(
          rootContext,
          title: '切换远端分辨率为 $w × $h？',
          message: '将修改远端显示器输出分辨率。若画面比例异常，可在「画面」面板点击「恢复原分辨率」。',
          confirmLabel: '确认切换',
          icon: Icons.aspect_ratio_rounded,
        );
        if (!confirmed) return;
        await bind.sessionChangeResolution(
          sessionId: ffi.sessionId,
          display: pi.currentDisplay,
          width: w,
          height: h,
        );
        showToast('已请求切换分辨率：$w × $h');
      }));
      return;
    }
    await bind.sessionChangeResolution(
      sessionId: ffi.sessionId,
      display: pi.currentDisplay,
      width: w,
      height: h,
    );
    showToast('已请求恢复原分辨率：$w × $h');
    widget.onClose();
  }

  ({
    int curW,
    int curH,
    Resolution? fitRes,
    Display? display,
    bool showOriginal,
  }) _resolveDisplayResolutionInfo() {
    final display = pi.tryGetDisplayIfNotAllDisplay();
    final scale = pi.scaleOfDisplay(pi.currentDisplay);
    final curW = ((ffi.ffiModel.rect?.width ?? 0) / scale).round();
    final curH = ((ffi.ffiModel.rect?.height ?? 0) / scale).round();

    Resolution? fitRes;
    if (_localResolution != null) {
      if (ffi.ffiModel.isVirtualDisplayResolution) {
        fitRes = _localResolution;
      } else {
        for (final r in pi.resolutions) {
          if (r.width == _localResolution!.width &&
              r.height == _localResolution!.height) {
            fitRes = r;
            break;
          }
        }
      }
    }

    final showOriginal = display != null &&
        ffi.ffiModel.isOriginalResolutionSet &&
        !ffi.ffiModel.isOriginalResolution &&
        !display.isVirtualDisplayResolution;

    return (
      curW: curW,
      curH: curH,
      fitRes: fitRes,
      display: display,
      showOriginal: showOriginal,
    );
  }

  Future<void> _spanAcrossLocalMonitors() async {
    widget.onClose();
    await bind.sessionSetUseAllMyDisplaysForTheRemoteSession(
      sessionId: ffi.sessionId,
      value: 'Y',
    );
    await ffi.ffiModel.tryUseAllMyDisplaysForTheRemoteSession(widget.id);
    showToast('已将远端屏幕铺满本机全部显示器');
  }

  @override
  Widget build(BuildContext context) {
    final supportsResolutions = ffi.ffiModel.keyboard &&
        pi.currentDisplay != kAllDisplayValue &&
        (ffi.ffiModel.isVirtualDisplayResolution || pi.resolutions.length > 1);
    final hasMultiMonitors = pi.displays.length > 1;
    final hasVirtualDisplay = showVirtualDisplayMenu(ffi);
    final supportsTrueColor = versionCmp(pi.version, '1.2.4') >= 0;
    final resInfo = _resolveDisplayResolutionInfo();
    final showTopResolutionQuickBar = supportsResolutions &&
        ((resInfo.fitRes != null &&
                (resInfo.fitRes!.width != resInfo.curW ||
                    resInfo.fitRes!.height != resInfo.curH)) ||
            resInfo.showOriginal);

    final maxBodyHeight = (MediaQuery.sizeOf(context).height * 0.76)
        .clamp(280.0, 620.0);

    return AppleDarkGlassPanel(
      width: 316,
      padding: const EdgeInsets.all(12),
      child: _loading
          ? const SizedBox(
              height: 104,
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation(Color(0xFF0A84FF)),
                  ),
                ),
              ),
            )
          : ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxBodyHeight),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
              children: [
                _sectionTitle('画质场景'),
                const SizedBox(height: 7),
                AppleDarkSegmentedControl<String>(
                  selected: _imageQuality,
                  onChanged: (v) => unawaited(_selectQualityMode(v)),
                  items: const [
                    (value: kRemoteImageQualityBest, label: '清晰'),
                    (value: kRemoteImageQualityBalanced, label: '高帧'),
                    (value: kRemoteImageQualityLow, label: '省流'),
                    (value: kRemoteImageQualityCustom, label: '自定义'),
                  ],
                ),

                // Quick FPS chips & Custom quality slider
                if (_canSetFps) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Text(
                        '目标帧率',
                        style:
                            TextStyle(fontSize: 12, color: Color(0xFFA1A1A6)),
                      ),
                      const Spacer(),
                      for (final fps in const [30, 60, 90, 120]) ...[
                        _DarkChip(
                          label: '$fps',
                          active: _customFps == fps,
                          onTap: () async {
                            setState(() => _customFps = fps);
                            await bind.sessionSetCustomFps(
                                sessionId: ffi.sessionId, fps: fps);
                            showToast('目标帧率：$fps FPS');
                          },
                        ),
                        if (fps != 120) const SizedBox(width: 4),
                      ],
                    ],
                  ),
                ],

                if (_imageQuality == kRemoteImageQualityCustom) ...[
                  const SizedBox(height: 6),
                  _buildSliderRow(
                    label: '画质码率',
                    valueText: '$_customQuality%',
                    value: _customQuality.toDouble(),
                    min: kMinQuality,
                    max: _canSetMoreQuality ? kMaxMoreQuality : kMaxQuality,
                    onChanged: (v) => setState(() => _customQuality = v.round()),
                    onChangeEnd: (v) async {
                      await bind.sessionSetCustomImageQuality(
                        sessionId: ffi.sessionId,
                        value: v.round(),
                      );
                    },
                  ),
                ],

                _divider(),

                // View Scale
                _sectionTitle('画面比例'),
                const SizedBox(height: 7),
                AppleDarkSegmentedControl<String>(
                  selected: _viewStyle,
                  onChanged: (v) => unawaited(_setViewStyle(v)),
                  items: const [
                    (value: kRemoteViewStyleAdaptive, label: '适应窗口'),
                    (value: kRemoteViewStyleOriginal, label: '原始 1:1'),
                    (value: kRemoteViewStyleCustom, label: '自定义'),
                  ],
                ),
                if (_viewStyle == kRemoteViewStyleCustom) ...[
                  const SizedBox(height: 6),
                  _buildSliderRow(
                    label: '缩放倍率',
                    valueText: '$_customScalePercent%',
                    value: _customScalePercent.clamp(25, 250).toDouble(),
                    min: 25,
                    max: 250,
                    onChanged: (v) =>
                        setState(() => _customScalePercent = v.round()),
                    onChangeEnd: (v) => unawaited(_setCustomScale(v.round())),
                  ),
                ],
                if (_viewStyle != kRemoteViewStyleAdaptive) ...[
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      const Text(
                        '超出屏幕',
                        style:
                            TextStyle(fontSize: 12, color: Color(0xFFA1A1A6)),
                      ),
                      const Spacer(),
                      _DarkChip(
                        label: '滚动条',
                        active: _scrollStyle == kRemoteScrollStyleBar,
                        onTap: () =>
                            unawaited(_setScrollStyle(kRemoteScrollStyleBar)),
                      ),
                      const SizedBox(width: 4),
                      _DarkChip(
                        label: '边缘滚动',
                        active: _scrollStyle == kRemoteScrollStyleEdge,
                        onTap: () =>
                            unawaited(_setScrollStyle(kRemoteScrollStyleEdge)),
                      ),
                      const SizedBox(width: 4),
                      _DarkChip(
                        label: '随鼠平移',
                        active: _scrollStyle == kRemoteScrollStyleAuto,
                        onTap: () =>
                            unawaited(_setScrollStyle(kRemoteScrollStyleAuto)),
                      ),
                    ],
                  ),
                ],

                // Multi-monitor switcher + pop-out window controls
                if (hasMultiMonitors) ...[
                  _divider(),
                  _buildMonitorSection(true, false),
                ],

                // Virtual display management stays top-level whenever peer supports it
                if (hasVirtualDisplay) ...[
                  _divider(),
                  _buildMonitorSection(false, true),
                ],

                // Quick match-local / restore resolution action (especially handy on virtual displays)
                if (showTopResolutionQuickBar) ...[
                  const SizedBox(height: 8),
                  SessionQuickResolutionBanner(
                    fitWidth: (resInfo.fitRes != null &&
                            (resInfo.fitRes!.width != resInfo.curW ||
                                resInfo.fitRes!.height != resInfo.curH))
                        ? resInfo.fitRes!.width
                        : null,
                    fitHeight: (resInfo.fitRes != null &&
                            (resInfo.fitRes!.width != resInfo.curW ||
                                resInfo.fitRes!.height != resInfo.curH))
                        ? resInfo.fitRes!.height
                        : null,
                    originalWidth: resInfo.showOriginal
                        ? resInfo.display?.originalWidth
                        : null,
                    originalHeight: resInfo.showOriginal
                        ? resInfo.display?.originalHeight
                        : null,
                    onMatchLocal: resInfo.fitRes == null
                        ? null
                        : () => unawaited(_changeResolution(
                            resInfo.fitRes!.width, resInfo.fitRes!.height)),
                    onRestoreOriginal: resInfo.display == null
                        ? null
                        : () => unawaited(_changeResolution(
                              resInfo.display!.originalWidth,
                              resInfo.display!.originalHeight,
                              isRestoreOriginal: true,
                            )),
                  ),
                ],

                // Progressive disclosure: full resolution list, codec, 4:4:4
                _divider(),
                InkWell(
                  borderRadius: BorderRadius.circular(7),
                  onTap: () => setState(() => _showAdvanced = !_showAdvanced),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
                    child: Row(
                      children: [
                        Text(
                          supportsResolutions
                              ? '更多分辨率与视频编码'
                              : '视频编码与色彩',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: LinkDeskSessionPalette.inkSecondary,
                            fontFamilyFallback: AppleText.fontFallback,
                          ),
                        ),
                        const Spacer(),
                        if (!_showAdvanced)
                          Text(
                            _trueColor444
                                ? '${_codecLabel(_codecPref)} · 4:4:4'
                                : _codecLabel(_codecPref),
                            style: const TextStyle(
                              fontSize: 11,
                              color: LinkDeskSessionPalette.inkTertiary,
                              fontFamilyFallback: AppleText.fontFallback,
                            ),
                          ),
                        const SizedBox(width: 4),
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
                  if (supportsResolutions) ...[
                    const SizedBox(height: 10),
                    _buildResolutionsSection(),
                  ],
                  const SizedBox(height: 10),
                  _sectionTitle('视频编码'),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: _availableCodecs.map((codec) {
                      return _DarkChip(
                        label: _codecLabel(codec),
                        active: _codecPref == codec,
                        onTap: () => unawaited(_setCodec(codec)),
                      );
                    }).toList(),
                  ),
                  if (supportsTrueColor) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '真彩 4:4:4',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFFF5F5F7),
                              fontFamilyFallback: AppleText.fontFallback,
                            ),
                          ),
                        ),
                        Transform.scale(
                          scale: 0.74,
                          child: CupertinoSwitch(
                            value: _trueColor444,
                            activeColor: const Color(0xFF0A84FF),
                            onChanged: (_) => unawaited(_toggleTrueColor()),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
    );
  }

  Widget _buildResolutionsSection() {
    final display = pi.tryGetDisplayIfNotAllDisplay();
    final scale = pi.scaleOfDisplay(pi.currentDisplay);
    final curW = ((ffi.ffiModel.rect?.width ?? 0) / scale).round();
    final curH = ((ffi.ffiModel.rect?.height ?? 0) / scale).round();

    Resolution? fitRes;
    if (_localResolution != null) {
      if (ffi.ffiModel.isVirtualDisplayResolution) {
        fitRes = _localResolution;
      } else {
        for (final r in pi.resolutions) {
          if (r.width == _localResolution!.width &&
              r.height == _localResolution!.height) {
            fitRes = r;
            break;
          }
        }
      }
    }

    final showOriginal = display != null &&
        ffi.ffiModel.isOriginalResolutionSet &&
        !ffi.ffiModel.isOriginalResolution;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _sectionTitle('远端分辨率'),
            const Spacer(),
            Text(
              '当前 $curW×$curH',
              style: const TextStyle(
                fontSize: 11.5,
                color: Color(0xFF98989F),
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            if (fitRes != null &&
                (fitRes.width != curW || fitRes.height != curH))
              _DarkChip(
                label: '匹配本机 ${fitRes.width}×${fitRes.height}',
                active: false,
                highlight: true,
                onTap: () =>
                    unawaited(_changeResolution(fitRes!.width, fitRes.height)),
              ),
            if (showOriginal)
              _DarkChip(
                label:
                    '恢复原分辨率 ${display.originalWidth}×${display.originalHeight}',
                active: false,
                onTap: () => unawaited(_changeResolution(
                  display.originalWidth,
                  display.originalHeight,
                  isRestoreOriginal: true,
                )),
              ),
            ...pi.resolutions.take(8).map((r) {
              final active = r.width == curW && r.height == curH;
              return _DarkChip(
                label: '${r.width}×${r.height}',
                active: active,
                onTap: () => unawaited(_changeResolution(r.width, r.height)),
              );
            }),
          ],
        ),
      ],
    );
  }

  Widget _buildMonitorSection(bool hasMulti, bool hasVirtual) {
    final curDisplay = CurrentDisplayState.find(widget.id);
    final privacyState = PrivacyModeState.find(widget.id);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasMulti)
          Obx(() {
            final current = curDisplay.value;
            final privacyLocked = privacyState.isNotEmpty &&
                !allowDisplaySwitchInPrivacyMode(pi, privacyState.value);
            final monitors = <DisplayMonitorItem>[
              for (var i = 0; i < pi.displays.length; i++)
                DisplayMonitorItem(
                  index: i,
                  width: (pi.displays[i].width / pi.displays[i].scale).round(),
                  height:
                      (pi.displays[i].height / pi.displays[i].scale).round(),
                  isCurrent: current == i,
                  isVirtual: pi.displays[i].isVirtualDisplayResolution,
                ),
            ];
            return SessionMultiDisplaySection(
              monitors: monitors,
              isAllDisplaysSelected: current == kAllDisplayValue,
              supportsMultiWindow: !isWeb && pi.isSupportMultiDisplay,
              localMonitorCount: _localMonitorCount,
              privacyLocked: privacyLocked,
              onSelectInSameWindow: (index) {
                openMonitorInTheSameTab(index, ffi, pi, updateCursorPos: false);
                setState(() {});
              },
              onOpenInNewWindow: (!isWeb && pi.isSupportMultiDisplay)
                  ? (index) {
                      widget.onClose();
                      openMonitorInNewTabOrWindow(index, widget.id, pi);
                      showToast('已在独立窗口打开屏幕 ${index + 1}');
                    }
                  : null,
              onSelectAllDisplays: (!isWeb && pi.isSupportMultiDisplay)
                  ? () {
                      openMonitorInTheSameTab(kAllDisplayValue, ffi, pi,
                          updateCursorPos: false);
                      setState(() {});
                    }
                  : null,
              onSpanAllLocalMonitors: (!isWeb &&
                      pi.isSupportMultiDisplay &&
                      _localMonitorCount > 1)
                  ? () => unawaited(_spanAcrossLocalMonitors())
                  : null,
            );
          }),
        if (hasVirtual) ...[
          if (hasMulti) const SizedBox(height: 10),
          Obx(() {
            final privacyActive = privacyState.isNotEmpty;
            final rustDeskSlots =
                pi.isRustDeskIdd ? pi.RustDeskVirtualDisplays : const <int>[];
            final amyuniCount =
                pi.isAmyuniIdd ? pi.amyuniVirtualDisplayCount : 0;
            return SessionVirtualDisplaySection(
              isRustDeskIdd: pi.isRustDeskIdd,
              isAmyuniIdd: pi.isAmyuniIdd,
              activeRustDeskSlots: rustDeskSlots,
              amyuniCount: amyuniCount,
              maxVirtualDisplays: kMaxVirtualDisplayCount,
              privacyActive: privacyActive,
              onAddVirtualDisplay: () {
                if (pi.isRustDeskIdd) {
                  final nextSlot = nextAvailableVirtualDisplaySlot(
                    rustDeskSlots,
                    maxCount: kMaxVirtualDisplayCount,
                  );
                  if (nextSlot == null) return;
                  bind.sessionToggleVirtualDisplay(
                    sessionId: ffi.sessionId,
                    index: nextSlot,
                    on: true,
                  );
                  showToast('正在添加虚拟屏 $nextSlot…');
                } else if (pi.isAmyuniIdd) {
                  bind.sessionToggleVirtualDisplay(
                    sessionId: ffi.sessionId,
                    index: 0,
                    on: true,
                  );
                  showToast('正在添加虚拟屏…');
                }
              },
              onRemoveRustDeskSlot: (slot) {
                bind.sessionToggleVirtualDisplay(
                  sessionId: ffi.sessionId,
                  index: slot,
                  on: false,
                );
                showToast('已拔出虚拟屏 $slot');
              },
              onRemoveAllRustDesk: () {
                bind.sessionToggleVirtualDisplay(
                  sessionId: ffi.sessionId,
                  index: kAllVirtualDisplay,
                  on: false,
                );
                showToast('已拔出全部虚拟屏');
              },
              onRemoveOneAmyuni: () {
                bind.sessionToggleVirtualDisplay(
                  sessionId: ffi.sessionId,
                  index: 0,
                  on: false,
                );
                showToast('已移除一块虚拟屏');
              },
            );
          }),
        ],
      ],
    );
  }

  Widget _buildSliderRow({
    required String label,
    required String valueText,
    required double value,
    required double min,
    required double max,
    required ValueChanged<double> onChanged,
    required ValueChanged<double> onChangeEnd,
  }) {
    return Row(
      children: [
        Text(label,
            style: const TextStyle(
                fontSize: 12, color: LinkDeskSessionPalette.inkSecondary)),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              activeTrackColor: LinkDeskSessionPalette.accent,
              inactiveTrackColor: Colors.white.withOpacity(0.14),
              thumbColor: Colors.white,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
        ),
        SizedBox(
          width: 42,
          child: Text(
            valueText,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: LinkDeskSessionPalette.inkPrimary,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }

  Widget _sectionTitle(String text) => Text(
        text,
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: LinkDeskSessionPalette.inkTertiary,
          letterSpacing: 0.2,
          fontFamilyFallback: AppleText.fontFallback,
        ),
      );

  Widget _divider() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Divider(height: 1, color: Colors.white.withOpacity(0.09)),
      );
}

class _DarkChip extends StatefulWidget {
  const _DarkChip({
    required this.label,
    required this.active,
    required this.onTap,
    this.highlight = false,
  });

  final String label;
  final bool active;
  final bool highlight;
  final VoidCallback? onTap;

  @override
  State<_DarkChip> createState() => _DarkChipState();
}

class _DarkChipState extends State<_DarkChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final disabled = widget.onTap == null;
    final bg = widget.active
        ? LinkDeskSessionPalette.accent
        : (widget.highlight
            ? LinkDeskSessionPalette.accent.withOpacity(_hovered ? 0.34 : 0.24)
            : Colors.white.withOpacity(_hovered && !disabled ? 0.16 : 0.08));
    final fg = widget.active
        ? Colors.white
        : (widget.highlight
            ? LinkDeskSessionPalette.accentTint
            : LinkDeskSessionPalette.inkSoft);

    return MouseRegion(
      cursor: disabled ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Opacity(
          opacity: disabled ? 0.4 : 1.0,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                color: widget.active
                    ? LinkDeskSessionPalette.accentHover
                    : Colors.white.withOpacity(0.08),
                width: 0.8,
              ),
            ),
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: widget.active ? FontWeight.w600 : FontWeight.w500,
                color: fg,
                fontFeatures: const [FontFeature.tabularFigures()],
                fontFamilyFallback: AppleText.fontFallback,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
