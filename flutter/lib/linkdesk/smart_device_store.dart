import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Available connection routes for a single logical device, ordered by speed.
enum SmartRouteKind { lan, tailscale, rustdeskId }

extension SmartRouteLabel on SmartRouteKind {
  String get label {
    switch (this) {
      case SmartRouteKind.lan:
        return '局域网直连';
      case SmartRouteKind.tailscale:
        return 'Tailscale';
      case SmartRouteKind.rustdeskId:
        return 'RustDesk ID';
    }
  }

  String get shortLabel {
    switch (this) {
      case SmartRouteKind.lan:
        return '局域网';
      case SmartRouteKind.tailscale:
        return 'Tailscale';
      case SmartRouteKind.rustdeskId:
        return 'ID';
    }
  }
}

/// Preferred default quality scene saved per smart device.
class SmartDevicePreset {
  SmartDevicePreset._();
  static const String office = 'office';
  static const String smooth = 'smooth';
  static const String low = 'low';
}

/// Preferred default scale mode saved per smart device.
class SmartDeviceScale {
  SmartDeviceScale._();
  static const String adaptive = 'adaptive';
  static const String original = 'original';
}

/// Device card preview cover mode (defaults to pure OS desktop wallpaper).
class SmartDeviceCoverMode {
  SmartDeviceCoverMode._();
  static const String osWallpaper = 'os_wallpaper';
  static const String customImage = 'custom_image';
  static const String liveCapture = 'live_capture';
}

/// Preset quick groups surfaced in everyday device management.
class SmartDeviceGroups {
  SmartDeviceGroups._();
  static const List<String> presets = ['办公', '家用', '服务器'];
}

/// Summary returned after importing a Gdesk device backup JSON.
class SmartDeviceBackupImportResult {
  const SmartDeviceBackupImportResult({
    required this.imported,
    required this.updated,
    required this.skipped,
  });

  final int imported;
  final int updated;
  final int skipped;

  int get totalProcessed => imported + updated + skipped;
}

/// Device record supporting multi-route auto-selection (LAN -> Tailscale -> ID)
/// and per-device Apple-style connection preferences.
class SmartDevice {
  SmartDevice({
    required this.uid,
    required this.name,
    this.platform = 'Mac OS',
    this.lanAddress = '',
    this.tailscaleAddress = '',
    this.rustdeskId = '',
    this.group = '',
    this.note = '',
    this.pinned = false,
    this.lastConnectedAt = '',
    this.lastRoute = '',
    this.preferredPreset = SmartDevicePreset.office,
    this.preferredScale = SmartDeviceScale.adaptive,
    this.reverseMouseWheel = false,
    this.coverMode = SmartDeviceCoverMode.osWallpaper,
    this.customCoverPath = '',
  });

  final String uid;
  final String name;
  final String platform;
  final String lanAddress;
  final String tailscaleAddress;
  final String rustdeskId;
  final String group;
  final String note;
  final bool pinned;
  final String lastConnectedAt;
  final String lastRoute;
  final String preferredPreset;
  final String preferredScale;
  final bool reverseMouseWheel;
  final String coverMode;
  final String customCoverPath;

  bool get hasAnyRoute =>
      lanAddress.trim().isNotEmpty ||
      tailscaleAddress.trim().isNotEmpty ||
      rustdeskId.trim().isNotEmpty;

  String get primarySubtitle {
    if (lanAddress.trim().isNotEmpty) return lanAddress.trim();
    if (tailscaleAddress.trim().isNotEmpty) return tailscaleAddress.trim();
    return rustdeskId.trim();
  }

  bool matchesAddress(String raw) {
    final normalized = SmartRouteClassifier.normalizeInput(raw).toLowerCase();
    if (normalized.isEmpty) return false;
    return SmartRouteClassifier.normalizeInput(lanAddress).toLowerCase() ==
            normalized ||
        SmartRouteClassifier.normalizeInput(tailscaleAddress).toLowerCase() ==
            normalized ||
        SmartRouteClassifier.normalizeInput(rustdeskId).toLowerCase() ==
            normalized;
  }

  List<({SmartRouteKind kind, String target})> get configuredRoutes {
    final list = <({SmartRouteKind kind, String target})>[];
    if (lanAddress.trim().isNotEmpty) {
      list.add((kind: SmartRouteKind.lan, target: lanAddress.trim()));
    }
    if (tailscaleAddress.trim().isNotEmpty) {
      list.add(
          (kind: SmartRouteKind.tailscale, target: tailscaleAddress.trim()));
    }
    if (rustdeskId.trim().isNotEmpty) {
      list.add((kind: SmartRouteKind.rustdeskId, target: rustdeskId.trim()));
    }
    return list;
  }

  /// Creates a pre-classified SmartDevice from a discovered/recent peer record.
  factory SmartDevice.fromPeer({
    required String addressOrId,
    String alias = '',
    String hostname = '',
    String platform = 'Windows',
    String? uid,
  }) {
    final cleaned = SmartRouteClassifier.normalizeInput(addressOrId);
    final kind = SmartRouteClassifier.classifyAddress(cleaned);
    final resolvedName = alias.trim().isNotEmpty
        ? alias.trim()
        : (hostname.trim().isNotEmpty ? hostname.trim() : cleaned);
    final normalizedPlatform =
        platform.trim().isEmpty ? 'Windows' : platform.trim();
    return SmartDevice(
      uid: uid ?? DateTime.now().microsecondsSinceEpoch.toString(),
      name: resolvedName,
      platform: normalizedPlatform,
      lanAddress: kind == SmartRouteKind.lan ? cleaned : '',
      tailscaleAddress: kind == SmartRouteKind.tailscale ? cleaned : '',
      rustdeskId: kind == SmartRouteKind.rustdeskId ? cleaned : '',
    );
  }

  SmartDevice copyWith({
    String? name,
    String? platform,
    String? lanAddress,
    String? tailscaleAddress,
    String? rustdeskId,
    String? group,
    String? note,
    bool? pinned,
    String? lastConnectedAt,
    String? lastRoute,
    String? preferredPreset,
    String? preferredScale,
    bool? reverseMouseWheel,
    String? coverMode,
    String? customCoverPath,
  }) {
    return SmartDevice(
      uid: uid,
      name: name ?? this.name,
      platform: platform ?? this.platform,
      lanAddress: lanAddress ?? this.lanAddress,
      tailscaleAddress: tailscaleAddress ?? this.tailscaleAddress,
      rustdeskId: rustdeskId ?? this.rustdeskId,
      group: group ?? this.group,
      note: note ?? this.note,
      pinned: pinned ?? this.pinned,
      lastConnectedAt: lastConnectedAt ?? this.lastConnectedAt,
      lastRoute: lastRoute ?? this.lastRoute,
      preferredPreset: preferredPreset ?? this.preferredPreset,
      preferredScale: preferredScale ?? this.preferredScale,
      reverseMouseWheel: reverseMouseWheel ?? this.reverseMouseWheel,
      coverMode: coverMode ?? this.coverMode,
      customCoverPath: customCoverPath ?? this.customCoverPath,
    );
  }

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'name': name,
        'platform': platform,
        'lanAddress': lanAddress,
        'tailscaleAddress': tailscaleAddress,
        'rustdeskId': rustdeskId,
        'group': group,
        'note': note,
        'pinned': pinned,
        'lastConnectedAt': lastConnectedAt,
        'lastRoute': lastRoute,
        'preferredPreset': preferredPreset,
        'preferredScale': preferredScale,
        'reverseMouseWheel': reverseMouseWheel,
        'coverMode': coverMode,
        'customCoverPath': customCoverPath,
      };

  factory SmartDevice.fromJson(Map<String, dynamic> json) {
    final platform = (json['platform'] as String?) ?? 'Mac OS';
    return SmartDevice(
      uid: (json['uid'] as String?) ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      name: (json['name'] as String?) ?? '',
      platform: platform,
      lanAddress: (json['lanAddress'] as String?) ?? '',
      tailscaleAddress: (json['tailscaleAddress'] as String?) ?? '',
      rustdeskId: (json['rustdeskId'] as String?) ?? '',
      group: (json['group'] as String?)?.trim() ?? '',
      note: (json['note'] as String?)?.trim() ?? '',
      pinned: json['pinned'] == true,
      lastConnectedAt: (json['lastConnectedAt'] as String?) ?? '',
      lastRoute: (json['lastRoute'] as String?) ?? '',
      preferredPreset:
          (json['preferredPreset'] as String?) ?? SmartDevicePreset.office,
      preferredScale:
          (json['preferredScale'] as String?) ?? SmartDeviceScale.adaptive,
      reverseMouseWheel: json['reverseMouseWheel'] == true,
      coverMode: (json['coverMode'] as String?) ?? SmartDeviceCoverMode.osWallpaper,
      customCoverPath: (json['customCoverPath'] as String?) ?? '',
    );
  }
}

class RouteProbeOutcome {
  const RouteProbeOutcome({
    required this.kind,
    required this.target,
    required this.reachable,
    this.latencyMs,
    this.statusVerified = true,
  });

  final SmartRouteKind kind;
  final String target;
  final bool reachable;
  final int? latencyMs;

  /// Whether reachability has been actively verified (TCP probe or
  /// `callback_query_onlines`). False for unqueried RustDesk ID fallback.
  final bool statusVerified;
}

class ResolvedConnectRoute {
  const ResolvedConnectRoute({
    required this.kind,
    required this.target,
    this.latencyMs,
    this.failedOverFrom,
  });

  final SmartRouteKind kind;
  final String target;
  final int? latencyMs;
  final SmartRouteKind? failedOverFrom;
}

class DeviceProbeSummary {
  const DeviceProbeSummary({
    required this.bestRoute,
    required this.outcomes,
    required this.checkedAt,
  });

  final RouteProbeOutcome? bestRoute;
  final List<RouteProbeOutcome> outcomes;
  final DateTime checkedAt;
}

class LocalNetworkDiagnosis {
  const LocalNetworkDiagnosis({
    required this.lanIps,
    required this.tailscaleIps,
    required this.fakeIpDetected,
    required this.rendezvousResolvedIp,
    required this.checkedAt,
  });

  final List<String> lanIps;
  final List<String> tailscaleIps;
  final bool fakeIpDetected;
  final String? rendezvousResolvedIp;
  final DateTime checkedAt;
}

typedef TcpProbeFn = Future<int?> Function(
    String host, int port, Duration timeout);

/// Pure utility helpers for parsing direct addresses, ports, and route types.
class SmartRouteClassifier {
  SmartRouteClassifier._();

  static const int defaultDirectPort = 21118;

  static final RegExp _ipv4Re = RegExp(
      r'^((25[0-5]|2[0-4]\d|[01]?\d\d?)\.){3}(25[0-5]|2[0-4]\d|[01]?\d\d?)(:(\d{1,5}))?$');

  static final RegExp _rustdeskIdRe = RegExp(r'^[0-9]{6,16}(/r)?$');

  static String normalizeInput(String raw) => raw.replaceAll(' ', '').trim();

  static bool isIpv4Target(String raw) {
    final s = normalizeInput(raw);
    final m = _ipv4Re.firstMatch(s);
    if (m == null) return false;
    final portStr = m.group(5);
    if (portStr != null) {
      final port = int.tryParse(portStr);
      if (port == null || port < 1 || port > 65535) return false;
    }
    return true;
  }

  static bool isRustDeskId(String raw) =>
      _rustdeskIdRe.hasMatch(normalizeInput(raw));

  /// Classifies an IPv4 address into Tailscale CGNAT (100.64.0.0/10) or LAN.
  static SmartRouteKind classifyAddress(String raw) {
    final s = normalizeInput(raw);
    if (!isIpv4Target(s)) return SmartRouteKind.rustdeskId;
    final host = splitHostPort(s).host;
    final parts = host.split('.').map(int.parse).toList();
    if (parts[0] == 100 && parts[1] >= 64 && parts[1] <= 127) {
      return SmartRouteKind.tailscale;
    }
    return SmartRouteKind.lan;
  }

  static bool isFakeIp(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return false;
    final a = int.tryParse(parts[0]);
    final b = int.tryParse(parts[1]);
    return a == 198 && b != null && (b == 18 || b == 19);
  }

  static ({String host, int port}) splitHostPort(String target) {
    final s = normalizeInput(target);
    final idx = s.lastIndexOf(':');
    if (idx > 0 && idx < s.length - 1) {
      final port = int.tryParse(s.substring(idx + 1));
      if (port != null && port > 0 && port <= 65535) {
        return (host: s.substring(0, idx), port: port);
      }
    }
    return (host: s, port: defaultDirectPort);
  }

  /// Builds a deduplicated, priority-ordered list of connect candidates
  /// (`LAN -> Tailscale -> ID`), placing known-reachable direct routes first
  /// while preserving all configured fallback routes for live auto-failover.
  static List<({SmartRouteKind kind, String target})> buildOrderedConnectRoutes(
    SmartDevice device,
    DeviceProbeSummary? probe,
  ) {
    final configured = device.configuredRoutes;
    if (configured.isEmpty) return const [];
    final reachableMap = <SmartRouteKind, bool>{};
    if (probe != null) {
      for (final o in probe.outcomes) {
        reachableMap[o.kind] = o.reachable;
      }
    }
    final ordered = <({SmartRouteKind kind, String target})>[];
    void addIfPresent(SmartRouteKind kind) {
      for (final r in configured) {
        if (r.kind == kind && !ordered.any((e) => e.kind == kind)) {
          ordered.add(r);
        }
      }
    }

    // 1. Known-reachable direct routes first (LAN before Tailscale).
    for (final kind in const [SmartRouteKind.lan, SmartRouteKind.tailscale]) {
      if (reachableMap[kind] == true) addIfPresent(kind);
    }
    // 2. Unprobed or previously unreachable direct routes (LAN before Tailscale).
    for (final kind in const [SmartRouteKind.lan, SmartRouteKind.tailscale]) {
      addIfPresent(kind);
    }
    // 3. Always keep RustDesk ID as final fallback when configured.
    addIfPresent(SmartRouteKind.rustdeskId);
    return ordered;
  }

  /// Picks the fastest reachable direct route, falling back to RustDesk ID
  /// (incorporating live ID online/offline status from `queryOnlines` when known).
  static RouteProbeOutcome? pickBestOutcome(
    SmartDevice device,
    List<RouteProbeOutcome> outcomes, {
    bool? idOnline,
  }) {
    for (final kind in const [SmartRouteKind.lan, SmartRouteKind.tailscale]) {
      final hit = outcomes
          .where((o) => o.kind == kind && o.reachable)
          .cast<RouteProbeOutcome?>()
          .firstWhere((_) => true, orElse: () => null);
      if (hit != null) return hit;
    }
    if (device.rustdeskId.trim().isNotEmpty) {
      return RouteProbeOutcome(
        kind: SmartRouteKind.rustdeskId,
        target: normalizeInput(device.rustdeskId),
        reachable: idOnline ?? true,
        statusVerified: idOnline != null,
      );
    }
    // If only direct IP(s) are configured and probe timed out, still fall back
    // to the first configured IP so user can explicitly retry.
    final routes = device.configuredRoutes;
    if (routes.isNotEmpty) {
      return RouteProbeOutcome(
        kind: routes.first.kind,
        target: routes.first.target,
        reachable: false,
      );
    }
    return null;
  }

  /// Formats a clean, ready-to-paste remote assist invitation message.
  static String formatShareCredentials({
    required String id,
    String password = '',
    List<String> lanIps = const [],
    List<String> tailscaleIps = const [],
    bool directEnabled = false,
  }) {
    final lines = <String>[];
    final cleanId = id.trim();
    if (cleanId.isNotEmpty) {
      lines.add('设备 ID：$cleanId');
    }
    final cleanPwd = password.trim();
    if (cleanPwd.isNotEmpty && cleanPwd != '-') {
      lines.add('临时密码：$cleanPwd');
    }
    if (directEnabled && lanIps.isNotEmpty) {
      lines.add('局域网直连：${lanIps.first}');
    }
    if (directEnabled && tailscaleIps.isNotEmpty) {
      lines.add('Tailscale 直连：${tailscaleIps.first}');
    }
    return lines.join('\n');
  }

  /// Parses pasted remote-assist share text (from LinkDesk, UU Remote,
  /// RustDesk, or chat messages) into a target address/ID plus optional password.
  /// Returns `null` when the input does not look like a structured/credentialed
  /// share block so normal manual typing is never disturbed.
  static ParsedShareCredentials? parseShareCredentials(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final hasStructuredCue = trimmed.contains('\n') ||
        RegExp(r'(密码|验证码|口令|password|passcode|pwd|设备\s*id|直连)',
                caseSensitive: false)
            .hasMatch(trimmed);
    if (!hasStructuredCue) return null;

    String? lanIp;
    String? tailscaleIp;
    String? id;
    String? password;

    // 1. Extract password / verification code
    final pwdMatch = RegExp(
      r'(?:临时密码|访问密码|固定密码|安全密码|密码|验证码|口令|password|passcode|pwd)\s*[:：=]?\s*([A-Za-z0-9@#\$%\^&\*\-_\.\!\?\+]{3,64})',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (pwdMatch != null) {
      password = pwdMatch.group(1)?.trim();
    }

    // 2. Extract IPv4 addresses (LAN / Tailscale)
    final ipMatches = RegExp(r'\b(?:\d{1,3}\.){3}\d{1,3}(?::\d{1,5})?\b')
        .allMatches(trimmed);
    for (final m in ipMatches) {
      final candidate = m.group(0)!;
      final kind = classifyAddress(candidate);
      if (kind == SmartRouteKind.lan && lanIp == null) {
        lanIp = candidate;
      } else if (kind == SmartRouteKind.tailscale && tailscaleIp == null) {
        tailscaleIp = candidate;
      }
    }

    // 3. Extract RustDesk / remote numeric ID (grouped like "123 456 789" or continuous 7-16 digits)
    final labeledIdMatch = RegExp(
      r'(?:设备\s*ID|设备码|识别码|ID)\s*[:：=]?\s*([0-9][0-9\s\-]{5,18}[0-9])',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (labeledIdMatch != null) {
      final digits = labeledIdMatch.group(1)!.replaceAll(RegExp(r'[\s\-]'), '');
      if (_rustdeskIdRe.hasMatch(digits)) {
        id = digits;
      }
    }
    if (id == null) {
      final genericIdMatch =
          RegExp(r'(?<![\d\.])([0-9]{3}\s+[0-9]{3}\s+[0-9]{3,4}|[0-9]{7,12})(?![\d\.])')
              .firstMatch(trimmed);
      if (genericIdMatch != null) {
        final digits =
            genericIdMatch.group(1)!.replaceAll(RegExp(r'[\s\-]'), '');
        if (_rustdeskIdRe.hasMatch(digits)) {
          id = digits;
        }
      }
    }

    // Prefer fastest direct route if present alongside ID, else ID.
    final target = lanIp ?? tailscaleIp ?? id;
    if (target == null || target.isEmpty) return null;

    return ParsedShareCredentials(
      target: target,
      password: (password != null && password.isNotEmpty) ? password : null,
      lanIp: lanIp,
      tailscaleIp: tailscaleIp,
      rustdeskId: id,
    );
  }
}

class ParsedShareCredentials {
  const ParsedShareCredentials({
    required this.target,
    this.password,
    this.lanIp,
    this.tailscaleIp,
    this.rustdeskId,
  });

  final String target;
  final String? password;
  final String? lanIp;
  final String? tailscaleIp;
  final String? rustdeskId;
}

Future<int?> defaultTcpProbe(String host, int port, Duration timeout) async {
  final sw = Stopwatch()..start();
  Socket? socket;
  try {
    socket = await Socket.connect(host, port, timeout: timeout);
    sw.stop();
    return sw.elapsedMilliseconds;
  } catch (_) {
    return null;
  } finally {
    socket?.destroy();
  }
}

/// Manages LinkDesk's local smart devices, parallel TCP 21118 probes,
/// and network self-diagnosis without touching RustDesk's own storage format.
class SmartDeviceStore extends ChangeNotifier {
  SmartDeviceStore({
    String? storagePath,
    TcpProbeFn? probeFn,
  })  : _customStoragePath = storagePath,
        _probeFn = probeFn ?? defaultTcpProbe;

  static final SmartDeviceStore instance = SmartDeviceStore();

  final String? _customStoragePath;
  final TcpProbeFn _probeFn;

  List<SmartDevice> _devices = [];
  final Map<String, DeviceProbeSummary> _probes = {};
  final Map<String, bool> _idOnlineStates = {};
  final Set<String> _probingUids = {};
  LocalNetworkDiagnosis? _diagnosis;
  bool _loaded = false;
  bool _diagnosing = false;

  List<SmartDevice> get devices {
    final sorted = List<SmartDevice>.from(_devices);
    sorted.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return List.unmodifiable(sorted);
  }

  /// Distinct non-empty groups configured across saved devices.
  List<String> get availableGroups {
    final seen = <String>{};
    final result = <String>[];
    for (final preset in SmartDeviceGroups.presets) {
      if (_devices.any((d) => d.group.trim() == preset)) {
        seen.add(preset);
        result.add(preset);
      }
    }
    final extras = <String>[];
    for (final d in _devices) {
      final g = d.group.trim();
      if (g.isNotEmpty && seen.add(g)) {
        extras.add(g);
      }
    }
    extras.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    result.addAll(extras);
    return List.unmodifiable(result);
  }

  /// Filters saved devices by optional [query] (name, note, group, routes) and [group].
  List<SmartDevice> filterDevices({String query = '', String group = ''}) {
    final q = query.trim().toLowerCase();
    final compactQ = SmartRouteClassifier.normalizeInput(query).toLowerCase();
    final g = group.trim();
    return devices.where((d) {
      if (g.isNotEmpty && d.group.trim() != g) return false;
      if (q.isEmpty) return true;
      if (d.name.toLowerCase().contains(q)) return true;
      if (d.note.toLowerCase().contains(q)) return true;
      if (d.group.toLowerCase().contains(q)) return true;
      if (compactQ.isNotEmpty) {
        if (SmartRouteClassifier.normalizeInput(d.lanAddress)
            .toLowerCase()
            .contains(compactQ)) {
          return true;
        }
        if (SmartRouteClassifier.normalizeInput(d.tailscaleAddress)
            .toLowerCase()
            .contains(compactQ)) {
          return true;
        }
        if (SmartRouteClassifier.normalizeInput(d.rustdeskId)
            .toLowerCase()
            .contains(compactQ)) {
          return true;
        }
      }
      return false;
    }).toList(growable: false);
  }

  /// Normalized RustDesk IDs across all saved devices for `bind.queryOnlines`.
  List<String> get rustdeskIdsForOnlineQuery {
    final ids = <String>{};
    for (final d in _devices) {
      final clean = SmartRouteClassifier.normalizeInput(d.rustdeskId);
      if (clean.isNotEmpty && SmartRouteClassifier.isRustDeskId(clean)) {
        // Strip optional `/r` relay suffix when querying rendezvous status.
        ids.add(clean.replaceAll('/r', ''));
      }
    }
    return ids.toList(growable: false);
  }

  bool? idOnlineFor(String rustdeskId) {
    final clean =
        SmartRouteClassifier.normalizeInput(rustdeskId).replaceAll('/r', '');
    if (clean.isEmpty) return null;
    return _idOnlineStates[clean];
  }

  /// Merges online/offline RustDesk IDs returned by `callback_query_onlines`
  /// and refreshes cached probe summaries for affected devices.
  bool applyOnlineStatusUpdate({
    Iterable<String> onlines = const [],
    Iterable<String> offlines = const [],
  }) {
    var changed = false;
    for (final raw in onlines) {
      final id = SmartRouteClassifier.normalizeInput(raw).replaceAll('/r', '');
      if (id.isEmpty) continue;
      if (_idOnlineStates[id] != true) {
        _idOnlineStates[id] = true;
        changed = true;
      }
    }
    for (final raw in offlines) {
      final id = SmartRouteClassifier.normalizeInput(raw).replaceAll('/r', '');
      if (id.isEmpty) continue;
      if (_idOnlineStates[id] != false) {
        _idOnlineStates[id] = false;
        changed = true;
      }
    }
    if (!changed) return false;

    final now = DateTime.now();
    for (final d in _devices) {
      final idOnline = idOnlineFor(d.rustdeskId);
      if (idOnline == null) continue;
      final prev = _probes[d.uid];
      final existingDirectOutcomes = prev?.outcomes ?? const <RouteProbeOutcome>[];
      final best = SmartRouteClassifier.pickBestOutcome(
        d,
        existingDirectOutcomes,
        idOnline: idOnline,
      );
      _probes[d.uid] = DeviceProbeSummary(
        bestRoute: best,
        outcomes: existingDirectOutcomes,
        checkedAt: prev?.checkedAt ?? now,
      );
    }
    notifyListeners();
    return true;
  }

  /// Exports all saved devices into a clean portable JSON backup (no passwords
  /// or machine-local cover image paths).
  String exportBackupJson() {
    final sanitized = _devices.map((d) {
      final map = d.toJson();
      map['customCoverPath'] = '';
      if (map['coverMode'] == SmartDeviceCoverMode.customImage) {
        map['coverMode'] = SmartDeviceCoverMode.osWallpaper;
      }
      return map;
    }).toList();
    return const JsonEncoder.withIndent('  ').convert({
      'format': 'gdesk_devices_backup',
      'version': 2,
      'exportedAt': DateTime.now().toIso8601String(),
      'devices': sanitized,
    });
  }

  /// Imports devices from a Gdesk backup JSON (also compatible with raw
  /// `smart_devices.json`). Deduplicates by UID or any matching address.
  Future<SmartDeviceBackupImportResult> importBackupJson(
    String rawJson, {
    bool overwriteExisting = false,
    bool autoProbe = true,
  }) async {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic> || decoded['devices'] is! List) {
      throw const FormatException('备份文件格式无效：缺少 devices 列表');
    }
    final incoming = (decoded['devices'] as List)
        .whereType<Map<String, dynamic>>()
        .map(SmartDevice.fromJson)
        .where((d) => d.name.trim().isNotEmpty && d.hasAnyRoute)
        .toList();

    var imported = 0;
    var updated = 0;
    var skipped = 0;
    final touched = <SmartDevice>[];

    for (final item in incoming) {
      final cleanItem = item.copyWith(
        customCoverPath: '',
        coverMode: item.coverMode == SmartDeviceCoverMode.customImage
            ? SmartDeviceCoverMode.osWallpaper
            : item.coverMode,
      );
      final existingIdx = _findExistingIndex(cleanItem);
      if (existingIdx >= 0) {
        if (overwriteExisting) {
          final merged = _devices[existingIdx].copyWith(
            name: cleanItem.name,
            platform: cleanItem.platform,
            lanAddress: cleanItem.lanAddress,
            tailscaleAddress: cleanItem.tailscaleAddress,
            rustdeskId: cleanItem.rustdeskId,
            group: cleanItem.group,
            note: cleanItem.note,
            pinned: cleanItem.pinned,
            preferredPreset: cleanItem.preferredPreset,
            preferredScale: cleanItem.preferredScale,
            reverseMouseWheel: cleanItem.reverseMouseWheel,
          );
          _devices[existingIdx] = merged;
          touched.add(merged);
          updated++;
        } else {
          skipped++;
        }
      } else {
        final uidExists = _devices.any((d) => d.uid == cleanItem.uid);
        final toAdd = uidExists
            ? SmartDevice(
                uid:
                    '${DateTime.now().microsecondsSinceEpoch}_$imported',
                name: cleanItem.name,
                platform: cleanItem.platform,
                lanAddress: cleanItem.lanAddress,
                tailscaleAddress: cleanItem.tailscaleAddress,
                rustdeskId: cleanItem.rustdeskId,
                group: cleanItem.group,
                note: cleanItem.note,
                pinned: cleanItem.pinned,
                preferredPreset: cleanItem.preferredPreset,
                preferredScale: cleanItem.preferredScale,
                reverseMouseWheel: cleanItem.reverseMouseWheel,
              )
            : cleanItem;
        _devices.add(toAdd);
        touched.add(toAdd);
        imported++;
      }
    }

    if (imported > 0 || updated > 0) {
      notifyListeners();
      await _persist();
      if (autoProbe) {
        for (final d in touched) {
          unawaited(probeDevice(d));
        }
      }
    }
    return SmartDeviceBackupImportResult(
      imported: imported,
      updated: updated,
      skipped: skipped,
    );
  }

  int _findExistingIndex(SmartDevice candidate) {
    final byUid = _devices.indexWhere((d) => d.uid == candidate.uid);
    if (byUid >= 0) return byUid;
    for (var i = 0; i < _devices.length; i++) {
      final d = _devices[i];
      if (candidate.rustdeskId.trim().isNotEmpty &&
          d.matchesAddress(candidate.rustdeskId)) {
        return i;
      }
      if (candidate.lanAddress.trim().isNotEmpty &&
          d.matchesAddress(candidate.lanAddress)) {
        return i;
      }
      if (candidate.tailscaleAddress.trim().isNotEmpty &&
          d.matchesAddress(candidate.tailscaleAddress)) {
        return i;
      }
    }
    return -1;
  }

  bool get loaded => _loaded;
  bool get diagnosing => _diagnosing;
  LocalNetworkDiagnosis? get diagnosis => _diagnosis;

  DeviceProbeSummary? probeFor(String uid) => _probes[uid];
  bool isProbing(String uid) => _probingUids.contains(uid);

  SmartDevice? findByUid(String uid) {
    for (final d in _devices) {
      if (d.uid == uid) return d;
    }
    return null;
  }

  SmartDevice? findByAnyAddress(String target) {
    for (final d in _devices) {
      if (d.matchesAddress(target)) return d;
    }
    return null;
  }

  String _resolveStoragePath() {
    if (_customStoragePath != null) return _customStoragePath!;
    if (Platform.isWindows) {
      final localAppData = Platform.environment['LOCALAPPDATA'];
      if (localAppData != null && localAppData.isNotEmpty) {
        return p.join(localAppData, 'LinkDesk', 'smart_devices.json');
      }
    }
    final home = Platform.environment['HOME'] ?? Directory.current.path;
    return p.join(home, '.linkdesk', 'smart_devices.json');
  }

  Future<void> load({bool autoProbe = true}) async {
    final file = File(_resolveStoragePath());
    try {
      if (await file.exists()) {
        final raw = await file.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic> && decoded['devices'] is List) {
          _devices = (decoded['devices'] as List)
              .whereType<Map<String, dynamic>>()
              .map(SmartDevice.fromJson)
              .toList();
        }
      }
    } catch (e) {
      debugPrint('[LinkDesk] failed to load smart_devices.json: $e');
    }
    _loaded = true;
    notifyListeners();
    if (autoProbe && _devices.isNotEmpty) {
      unawaited(probeAll());
    }
  }

  Future<void> _persist() async {
    final path = _resolveStoragePath();
    final dir = Directory(p.dirname(path));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final tmp = File('$path.${DateTime.now().microsecondsSinceEpoch}.tmp');
    final payload = const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'devices': _devices.map((d) => d.toJson()).toList(),
    });
    try {
      await tmp.writeAsString(payload, flush: true);
      final target = File(path);
      if (await target.exists()) {
        await target.delete();
      }
      await tmp.rename(path);
    } finally {
      if (await tmp.exists()) {
        try {
          await tmp.delete();
        } catch (e) {
          debugPrint('[LinkDesk] cleanup devices temp file failed: $e');
        }
      }
    }
  }

  Future<void> upsert(SmartDevice device) async {
    final idx = _devices.indexWhere((d) => d.uid == device.uid);
    if (idx >= 0) {
      _devices[idx] = device;
    } else {
      _devices.add(device);
    }
    notifyListeners();
    await _persist();
    unawaited(probeDevice(device));
  }

  Future<void> remove(String uid) async {
    _devices.removeWhere((d) => d.uid == uid);
    _probes.remove(uid);
    notifyListeners();
    await _persist();
  }

  Future<void> togglePin(String uid) async {
    final idx = _devices.indexWhere((d) => d.uid == uid);
    if (idx < 0) return;
    _devices[idx] = _devices[idx].copyWith(pinned: !_devices[idx].pinned);
    notifyListeners();
    await _persist();
  }

  Future<void> markConnected(String uid, SmartRouteKind route) async {
    final idx = _devices.indexWhere((d) => d.uid == uid);
    if (idx < 0) return;
    final now = DateTime.now();
    final stamp =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    _devices[idx] = _devices[idx].copyWith(
      lastConnectedAt: stamp,
      lastRoute: route.shortLabel,
    );
    notifyListeners();
    await _persist();
  }

  Future<DeviceProbeSummary> probeDevice(
    SmartDevice device, {
    Duration timeout = const Duration(milliseconds: 750),
  }) async {
    _probingUids.add(device.uid);
    notifyListeners();
    try {
      final futures = <Future<RouteProbeOutcome>>[];
      if (device.lanAddress.trim().isNotEmpty) {
        final target = SmartRouteClassifier.normalizeInput(device.lanAddress);
        final hp = SmartRouteClassifier.splitHostPort(target);
        futures.add(_probeFn(hp.host, hp.port, timeout).then(
          (ms) => RouteProbeOutcome(
            kind: SmartRouteKind.lan,
            target: target,
            reachable: ms != null,
            latencyMs: ms,
          ),
        ));
      }
      if (device.tailscaleAddress.trim().isNotEmpty) {
        final target =
            SmartRouteClassifier.normalizeInput(device.tailscaleAddress);
        final hp = SmartRouteClassifier.splitHostPort(target);
        futures.add(_probeFn(hp.host, hp.port, timeout).then(
          (ms) => RouteProbeOutcome(
            kind: SmartRouteKind.tailscale,
            target: target,
            reachable: ms != null,
            latencyMs: ms,
          ),
        ));
      }
      final outcomes = await Future.wait(futures);
      final best = SmartRouteClassifier.pickBestOutcome(
        device,
        outcomes,
        idOnline: idOnlineFor(device.rustdeskId),
      );
      final summary = DeviceProbeSummary(
        bestRoute: best,
        outcomes: outcomes,
        checkedAt: DateTime.now(),
      );
      _probes[device.uid] = summary;
      return summary;
    } finally {
      _probingUids.remove(device.uid);
      notifyListeners();
    }
  }

  Future<void> probeAll() async {
    await Future.wait(_devices.map((d) => probeDevice(d)));
  }

  /// Resolves the fastest route before connecting. Reuses fresh (<20s) probes
  /// to keep one-click launch instantaneous, or runs a quick probe if stale.
  Future<RouteProbeOutcome?> resolveBestRoute(SmartDevice device) async {
    final cached = _probes[device.uid];
    if (cached != null &&
        DateTime.now().difference(cached.checkedAt) <
            const Duration(seconds: 20) &&
        cached.bestRoute != null &&
        cached.bestRoute!.reachable) {
      return cached.bestRoute;
    }
    final fresh = await probeDevice(
      device,
      timeout: const Duration(milliseconds: 600),
    );
    return fresh.bestRoute;
  }

  /// Live multi-route connect resolution with automatic failover
  /// (`LAN -> Tailscale -> RustDesk ID`). Always verifies direct IP routes
  /// live before launching so a stale LAN cache immediately fails over to
  /// Tailscale or ID without trapping the user on a dead timeout dialog.
  Future<ResolvedConnectRoute?> resolveBestRouteWithFailover(
    SmartDevice device, {
    Duration probeTimeout = const Duration(milliseconds: 550),
  }) async {
    final candidates =
        SmartRouteClassifier.buildOrderedConnectRoutes(device, _probes[device.uid]);
    if (candidates.isEmpty) return null;

    final primaryKind = candidates.first.kind;
    final liveOutcomes = <RouteProbeOutcome>[];

    for (final candidate in candidates) {
      if (candidate.kind == SmartRouteKind.rustdeskId) {
        final target = SmartRouteClassifier.normalizeInput(candidate.target);
        _recordFailoverProbeSummary(
          device,
          liveOutcomes,
          chosen: RouteProbeOutcome(
            kind: SmartRouteKind.rustdeskId,
            target: target,
            reachable: true,
          ),
        );
        return ResolvedConnectRoute(
          kind: SmartRouteKind.rustdeskId,
          target: target,
          failedOverFrom:
              primaryKind == SmartRouteKind.rustdeskId ? null : primaryKind,
        );
      }

      final target = SmartRouteClassifier.normalizeInput(candidate.target);
      final hp = SmartRouteClassifier.splitHostPort(target);
      final ms = await _probeFn(hp.host, hp.port, probeTimeout);
      final outcome = RouteProbeOutcome(
        kind: candidate.kind,
        target: target,
        reachable: ms != null,
        latencyMs: ms,
      );
      liveOutcomes.add(outcome);

      if (ms != null) {
        _recordFailoverProbeSummary(device, liveOutcomes, chosen: outcome);
        return ResolvedConnectRoute(
          kind: candidate.kind,
          target: target,
          latencyMs: ms,
          failedOverFrom: candidate.kind == primaryKind ? null : primaryKind,
        );
      }
    }

    // All configured direct routes are unreachable right now; return the
    // primary route so RustDesk surfaces its native diagnostic error dialog.
    final fallbackTarget =
        SmartRouteClassifier.normalizeInput(candidates.first.target);
    _recordFailoverProbeSummary(
      device,
      liveOutcomes,
      chosen: RouteProbeOutcome(
        kind: candidates.first.kind,
        target: fallbackTarget,
        reachable: false,
      ),
    );
    return ResolvedConnectRoute(
      kind: candidates.first.kind,
      target: fallbackTarget,
    );
  }

  void _recordFailoverProbeSummary(
    SmartDevice device,
    List<RouteProbeOutcome> outcomes, {
    required RouteProbeOutcome chosen,
  }) {
    _probes[device.uid] = DeviceProbeSummary(
      bestRoute: chosen,
      outcomes: outcomes,
      checkedAt: DateTime.now(),
    );
    notifyListeners();
  }

  /// Collects local LAN/Tailscale IPv4 addresses and checks if the public
  /// rendezvous host resolves to a proxy Fake-IP (198.18.0.0/15).
  Future<LocalNetworkDiagnosis> diagnoseLocalNetwork() async {
    _diagnosing = true;
    notifyListeners();
    try {
      final lanIps = <String>[];
      final tailscaleIps = <String>[];
      try {
        final interfaces = await NetworkInterface.list(
          type: InternetAddressType.IPv4,
          includeLinkLocal: false,
          includeLoopback: false,
        );
        for (final iface in interfaces) {
          final lower = iface.name.toLowerCase();
          if (lower.contains('wsl') ||
              lower.contains('hyper-v') ||
              lower.contains('default switch') ||
              lower.contains('vethernet') ||
              lower.contains('meta') ||
              lower.contains('clash')) {
            continue;
          }
          for (final addr in iface.addresses) {
            final ip = addr.address;
            if (SmartRouteClassifier.isFakeIp(ip)) continue;
            final kind = SmartRouteClassifier.classifyAddress(ip);
            if (kind == SmartRouteKind.tailscale) {
              if (!tailscaleIps.contains(ip)) tailscaleIps.add(ip);
            } else {
              if (!lanIps.contains(ip)) lanIps.add(ip);
            }
          }
        }
      } catch (e) {
        debugPrint('[LinkDesk] network interface scan failed: $e');
      }

      String? resolvedIp;
      bool fakeIp = false;
      try {
        final addrs = await InternetAddress.lookup('rs-ny.rustdesk.com')
            .timeout(const Duration(seconds: 2));
        for (final a in addrs) {
          if (a.type == InternetAddressType.IPv4) {
            resolvedIp = a.address;
            if (SmartRouteClassifier.isFakeIp(a.address)) {
              fakeIp = true;
              break;
            }
          }
        }
      } catch (e) {
        debugPrint('[LinkDesk] rendezvous DNS probe failed: $e');
      }

      final result = LocalNetworkDiagnosis(
        lanIps: lanIps,
        tailscaleIps: tailscaleIps,
        fakeIpDetected: fakeIp,
        rendezvousResolvedIp: resolvedIp,
        checkedAt: DateTime.now(),
      );
      _diagnosis = result;
      return result;
    } finally {
      _diagnosing = false;
      notifyListeners();
    }
  }
}
