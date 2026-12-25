import 'package:flutter/material.dart';

import 'apple_theme.dart';

/// Maps known RustDesk connection errors (raw English or translated Chinese) to
/// a single concise, actionable troubleshooting hint. Returns `null` when no
/// high-confidence diagnosis applies so unrelated dialogs stay clean.
String? diagnoseConnectionError({
  required String title,
  required String rawText,
  bool fakeIpDetected = false,
}) {
  final combined = '$title $rawText'.toLowerCase();
  if (combined.trim().isEmpty) return null;

  // 1. Rendezvous / Relay failure (very common under Clash/Mihomo Fake-IP)
  if (combined.contains('rendezvous') ||
      combined.contains('relay server') ||
      combined.contains('注册服务器') ||
      combined.contains('中继服务器')) {
    if (fakeIpDetected) {
      return '检测到代理 Fake-IP 接管 DNS，建议改用局域网 / Tailscale 直连或关闭代理规则';
    }
    return '建议确认网络或代理分流，同网段可直接填局域网 / Tailscale IP 直连';
  }

  // 2. Public server login requirement
  if (combined.contains('login required') ||
      combined.contains('login_required') ||
      combined.contains('sign in') ||
      combined.contains('需要登录')) {
    return '公共服务器要求控制端登录账号；局域网或 Tailscale 直连无需登录';
  }

  // 3. Direct IP refused / port blocked
  if (combined.contains('connection refused') ||
      combined.contains('os error 10061') ||
      combined.contains('os error 61') ||
      combined.contains('direct ip')) {
    return '请确认对方已开启「允许 IP 直接访问」，且防火墙放行 TCP 21118 端口';
  }

  // 4. Remote peer offline
  if (combined.contains('remote desktop is offline') ||
      combined.contains('远程电脑处于离线状态') ||
      rawText.trim().toLowerCase() == 'offline') {
    return '对方可能已休眠或未运行服务；同局域网可先尝试「唤醒 (WoL)」';
  }

  // 5. Timeout / deadline
  if (combined.contains('timeout') ||
      combined.contains('timed out') ||
      combined.contains('deadline has elapsed') ||
      combined.contains('os error 10060') ||
      combined.contains('连接超时')) {
    return '连接超时：请检查是否在同一网络 / Tailscale 在线，或尝试切换备用线路';
  }

  // 6. ID does not exist
  if (combined.contains('id does not exist') || combined.contains('id 不存在')) {
    return '请核对设备 ID 是否正确，或确认对方已连上相同中继服务器';
  }

  // 7. Reset by peer
  if (combined.contains('reset by the peer') || combined.contains('连接被对方关闭')) {
    return '对方结束了会话或重启了服务，稍候重试即可';
  }

  // 8. macOS / OS permissions
  if (combined.contains('screen recording') ||
      combined.contains('accessibility') ||
      combined.contains('屏幕录制') ||
      combined.contains('辅助功能')) {
    return '请在对方系统设置 → 隐私与安全性中开启「屏幕录制」与「辅助功能」权限';
  }

  return null;
}

/// Compact single-line troubleshooting hint strip appended to error dialogs.
Widget buildConnectionErrorHintBanner(BuildContext context, String hint) {
  final p = ApplePalette.of(context);
  return Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: p.accentSoft,
        borderRadius: BorderRadius.circular(AppleRadius.sm),
        border: Border.all(
          color: p.accent.withOpacity(0.24),
          width: 0.8,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1.5),
            child: Icon(
              Icons.tips_and_updates_outlined,
              size: 14,
              color: p.accent,
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              hint,
              style: AppleText.caption(p, size: 12).copyWith(
                color: p.ink,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
