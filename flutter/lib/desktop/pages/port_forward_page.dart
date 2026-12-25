import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/linkdesk/apple_theme.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

const double _kColumn1Width = 30;
const double _kColumn4Width = 96;
const double _kRowHeight = 48;
const double _kTextLeftMargin = 16;

class _PortForward {
  int localPort;
  String remoteHost;
  int remotePort;

  _PortForward.fromJson(List<dynamic> json)
      : localPort = json[0] as int,
        remoteHost = json[1] as String,
        remotePort = json[2] as int;
}

class PortForwardPage extends StatefulWidget {
  PortForwardPage({
    Key? key,
    required this.id,
    required this.password,
    this.loginMethod = '',
    required this.tabController,
    required this.isRDP,
    required this.isSharedPassword,
    this.forceRelay,
    this.connToken,
  }) : super(key: key);
  final String id;
  final String? password;
  final String loginMethod;
  final DesktopTabController tabController;
  final bool isRDP;
  final bool? forceRelay;
  final bool? isSharedPassword;
  final String? connToken;
  final SimpleWrapper<State<PortForwardPage>?> _lastState = SimpleWrapper(null);

  FFI get ffi => (_lastState.value! as _PortForwardPageState)._ffi;

  @override
  State<PortForwardPage> createState() {
    final state = _PortForwardPageState();
    _lastState.value = state;
    return state;
  }
}

class _PortForwardPageState extends State<PortForwardPage>
    with AutomaticKeepAliveClientMixin {
  final TextEditingController localPortController = TextEditingController();
  final TextEditingController remoteHostController = TextEditingController();
  final TextEditingController remotePortController = TextEditingController();
  RxList<_PortForward> pfs = RxList.empty(growable: true);
  late FFI _ffi;

  @override
  void initState() {
    super.initState();
    _ffi = FFI(null);
    _ffi.start(widget.id,
        isPortForward: true,
        password: widget.password,
        loginMethod: widget.loginMethod,
        isSharedPassword: widget.isSharedPassword,
        forceRelay: widget.forceRelay,
        connToken: widget.connToken,
        isRdp: widget.isRDP);
    Get.put<FFI>(_ffi, tag: 'pf_${widget.id}');
    debugPrint("Port forward page init success with id ${widget.id}");
    // Call onSelected in post frame callback, since we cannot guarantee that the callback will not call setState.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.tabController.onSelected?.call(widget.id);
    });
  }

  @override
  void dispose() {
    _ffi.close();
    _ffi.dialogManager.dismissAll();
    Get.delete<FFI>(tag: 'pf_${widget.id}');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = ApplePalette.of(context);
    return Scaffold(
      backgroundColor: p.canvas,
      body: FutureBuilder(future: () async {
        if (!widget.isRDP) {
          refreshTunnelConfig();
        }
      }(), builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                buildPrompt(context),
                Flexible(
                  child: AppleSurfaceCard(
                    padding: EdgeInsets.zero,
                    radius: AppleRadius.md,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(AppleRadius.md),
                      child:
                          widget.isRDP ? buildRdp(context) : buildTunnel(context),
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        return const Offstage();
      }),
    );
  }

  buildPrompt(BuildContext context) {
    final p = ApplePalette.of(context);
    return Obx(() => Offstage(
          offstage: pfs.isEmpty && !widget.isRDP,
          child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: p.greenSoft,
              borderRadius: BorderRadius.circular(AppleRadius.md),
              border: Border.all(color: p.green.withOpacity(0.28), width: 0.9),
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: p.green,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        translate('Listening ...'),
                        style: AppleText.body(p,
                                size: 13.5, weight: FontWeight.w600)
                            .copyWith(color: p.green),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        translate('not_close_tcp_tip'),
                        style: AppleText.caption(p, size: 11.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ));
  }

  buildTunnel(BuildContext context) {
    final p = ApplePalette.of(context);
    text(String label) => Expanded(
          child: Text(
            translate(label),
            style: AppleText.caption(p, size: 12)
                .copyWith(fontWeight: FontWeight.w600),
          ).marginOnly(left: _kTextLeftMargin),
        );

    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme: Theme.of(context).colorScheme,
      ),
      child: Obx(() => ListView.builder(
          controller: ScrollController(),
          itemCount: pfs.length + 2,
          itemBuilder: ((context, index) {
            if (index == 0) {
              return Container(
                height: 34,
                decoration: BoxDecoration(
                  color: p.controlFill.withOpacity(0.55),
                  border: Border(bottom: BorderSide(color: p.hairline)),
                ),
                child: Row(children: [
                  text('Local Port'),
                  const SizedBox(width: _kColumn1Width),
                  text('Remote Host'),
                  text('Remote Port'),
                  SizedBox(
                    width: _kColumn4Width,
                    child: Text(
                      translate('Action'),
                      style: AppleText.caption(p, size: 12)
                          .copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                ]),
              );
            } else if (index == 1) {
              return buildTunnelAddRow(context);
            } else {
              return buildTunnelDataRow(context, pfs[index - 2], index - 2);
            }
          }))),
    );
  }

  buildTunnelAddRow(BuildContext context) {
    final p = ApplePalette.of(context);
    var portInputFormatter = [
      FilteringTextInputFormatter.allow(RegExp(
          r'^([0-9]|[1-9]\d|[1-9]\d{2}|[1-9]\d{3}|[1-5]\d{4}|6[0-4]\d{3}|65[0-4]\d{2}|655[0-2]\d|6553[0-5])$'))
    ];

    return Container(
      height: 52,
      decoration: BoxDecoration(
        color: p.card,
        border: Border(bottom: BorderSide(color: p.hairline)),
      ),
      child: Row(children: [
        buildTunnelInputCell(context,
            controller: localPortController,
            inputFormatters: portInputFormatter,
            hint: '8080'),
        SizedBox(
            width: _kColumn1Width,
            child: Icon(Icons.arrow_forward_rounded,
                size: 16, color: p.inkTertiary)),
        buildTunnelInputCell(context,
            controller: remoteHostController, hint: 'localhost'),
        buildTunnelInputCell(context,
            controller: remotePortController,
            inputFormatters: portInputFormatter,
            hint: '80'),
        SizedBox(
          width: _kColumn4Width,
          child: Padding(
            padding: const EdgeInsets.only(right: 12),
            child: AppleButton(
              label: translate('Add'),
              style: AppleButtonStyle.primary,
              compact: true,
              onPressed: () async {
                int? localPort = int.tryParse(localPortController.text);
                int? remotePort = int.tryParse(remotePortController.text);
                if (localPort != null &&
                    remotePort != null &&
                    (remoteHostController.text.isEmpty ||
                        remoteHostController.text.trim().isNotEmpty)) {
                  await bind.sessionAddPortForward(
                      sessionId: _ffi.sessionId,
                      localPort: localPort,
                      remoteHost: remoteHostController.text.trim().isEmpty
                          ? 'localhost'
                          : remoteHostController.text.trim(),
                      remotePort: remotePort);
                  localPortController.clear();
                  remoteHostController.clear();
                  remotePortController.clear();
                  refreshTunnelConfig();
                }
              },
            ),
          ),
        ),
      ]),
    );
  }

  buildTunnelInputCell(BuildContext context,
      {required TextEditingController controller,
      List<TextInputFormatter>? inputFormatters,
      String? hint}) {
    final p = ApplePalette.of(context);
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: TextField(
          controller: controller,
          inputFormatters: inputFormatters,
          style: AppleText.mono(p, size: 13),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: AppleText.caption(p, size: 12.5),
            filled: true,
            fillColor: p.controlFill,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
        ).workaroundFreezeLinuxMint(),
      ),
    );
  }

  Widget buildTunnelDataRow(BuildContext context, _PortForward pf, int index) {
    final p = ApplePalette.of(context);
    text(String label) => Expanded(
        child: Text(label, style: AppleText.mono(p, size: 13.5))
            .marginOnly(left: _kTextLeftMargin));

    return Container(
      height: _kRowHeight,
      decoration: BoxDecoration(
        color: index % 2 == 0 ? p.controlFill.withOpacity(0.32) : p.card,
        border: Border(bottom: BorderSide(color: p.hairline.withOpacity(0.6))),
      ),
      child: Row(children: [
        text(pf.localPort.toString()),
        SizedBox(
            width: _kColumn1Width,
            child: Icon(Icons.arrow_forward_rounded,
                size: 15, color: p.inkTertiary)),
        text(pf.remoteHost),
        text(pf.remotePort.toString()),
        SizedBox(
          width: _kColumn4Width,
          child: Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              iconSize: 17,
              splashRadius: 16,
              tooltip: translate('Remove'),
              icon: Icon(Icons.close_rounded, color: p.inkSecondary),
              onPressed: () async {
                await bind.sessionRemovePortForward(
                    sessionId: _ffi.sessionId, localPort: pf.localPort);
                refreshTunnelConfig();
              },
            ),
          ),
        ),
      ]),
    );
  }

  void refreshTunnelConfig() async {
    String peer = bind.mainGetPeerSync(id: widget.id);
    Map<String, dynamic> config = jsonDecode(peer);
    List<dynamic> infos = config['port_forwards'] as List;
    List<_PortForward> result = List.empty(growable: true);
    for (var e in infos) {
      result.add(_PortForward.fromJson(e));
    }
    pfs.value = result;
  }

  buildRdp(BuildContext context) {
    final p = ApplePalette.of(context);
    text1(String label) => Expanded(
          child: Text(
            translate(label),
            style: AppleText.caption(p, size: 12)
                .copyWith(fontWeight: FontWeight.w600),
          ).marginOnly(left: _kTextLeftMargin),
        );
    text2(String label) => Expanded(
          child: Text(label, style: AppleText.mono(p, size: 13.5))
              .marginOnly(left: _kTextLeftMargin),
        );
    return Theme(
      data: Theme.of(context)
          .copyWith(colorScheme: Theme.of(context).colorScheme),
      child: ListView.builder(
          controller: ScrollController(),
          itemCount: 2,
          itemBuilder: ((context, index) {
            if (index == 0) {
              return Container(
                height: 34,
                decoration: BoxDecoration(
                  color: p.controlFill.withOpacity(0.55),
                  border: Border(bottom: BorderSide(color: p.hairline)),
                ),
                child: Row(children: [
                  text1('Local Port'),
                  const SizedBox(width: _kColumn1Width),
                  text1('Remote Host'),
                  text1('Remote Port'),
                ]),
              );
            } else {
              return Container(
                height: 52,
                color: p.card,
                child: Row(children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(left: _kTextLeftMargin),
                        child: AppleButton(
                          label: translate('New RDP'),
                          style: AppleButtonStyle.primary,
                          compact: true,
                          onPressed: () =>
                              bind.sessionNewRdp(sessionId: _ffi.sessionId),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                      width: _kColumn1Width,
                      child: Icon(Icons.arrow_forward_rounded,
                          size: 15, color: p.inkTertiary)),
                  text2('localhost'),
                  text2('RDP'),
                ]),
              );
            }
          })),
    );
  }

  @override
  bool get wantKeepAlive => true;
}
