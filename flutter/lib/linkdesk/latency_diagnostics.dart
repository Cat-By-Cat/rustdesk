import 'package:flutter/material.dart';

import 'apple_theme.dart';

/// Pure diagnostic summary for an active remote session's latency & stream health
/// (inspired by UU Remote's DelayReasonTips + StatisticsPanel).
class LatencyDiagnosis {
  const LatencyDiagnosis({
    required this.gradeLabel,
    required this.gradeColor,
    required this.routeBadge,
    this.hint,
  });

  final String gradeLabel;
  final Color gradeColor;
  final String routeBadge;
  final String? hint;
}

class LatencyDiagnostics {
  LatencyDiagnostics._();

  static LatencyDiagnosis analyze({
    required int? delayMs,
    String? codecFormat,
    bool? isDirect,
  }) {
    final routeBadge = isDirect == true
        ? '直连'
        : (isDirect == false ? '中继' : '连接中');

    if (delayMs == null) {
      return LatencyDiagnosis(
        gradeLabel: '检测中',
        gradeColor: LinkDeskSessionPalette.inkDim,
        routeBadge: routeBadge,
      );
    }

    final codecUpper = (codecFormat ?? '').toUpperCase();
    final isLegacyCodec =
        codecUpper.contains('VP8') || codecUpper.contains('SOFTWARE');

    if (delayMs <= 35) {
      return LatencyDiagnosis(
        gradeLabel: isDirect == true ? '极速直连' : '流畅',
        gradeColor: LinkDeskSessionPalette.green,
        routeBadge: routeBadge,
      );
    }

    if (delayMs <= 95) {
      String? hint;
      if (isDirect == false) {
        hint = '当前走中继转发，局域网或 Tailscale 直连可进一步降延迟';
      } else if (isLegacyCodec) {
        hint = '当前编码效率较低，建议在设置中开启硬件编解码';
      }
      return LatencyDiagnosis(
        gradeLabel: '良好',
        gradeColor: LinkDeskSessionPalette.orange,
        routeBadge: routeBadge,
        hint: hint,
      );
    }

    String hint;
    if (isDirect == false) {
      hint = '中继延迟偏高，建议切换至局域网直连或 Tailscale 线路';
    } else if (isLegacyCodec) {
      hint = '软解/旧编码占用偏高，可在「画面」切 H264/H265 或降低帧率';
    } else {
      hint = '网络波动偏高，可在「画面」切至「极速省流」优先保跟手';
    }
    return LatencyDiagnosis(
      gradeLabel: '延迟偏高',
      gradeColor: LinkDeskSessionPalette.red,
      routeBadge: routeBadge,
      hint: hint,
    );
  }
}
