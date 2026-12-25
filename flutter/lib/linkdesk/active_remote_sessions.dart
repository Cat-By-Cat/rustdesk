import 'package:flutter/foundation.dart';

import 'smart_device_store.dart';

/// Represents an active outgoing remote desktop session running in a subwindow.
class ActiveRemoteSession {
  const ActiveRemoteSession({
    required this.peerId,
    required this.windowId,
    required this.startedAt,
  });

  final String peerId;
  final int windowId;
  final DateTime startedAt;

  String get normalizedPeerId =>
      SmartRouteClassifier.normalizeInput(peerId).toLowerCase();

  /// Formats live session elapsed duration (`MM:SS`, or `H:MM:SS` >= 1 hour).
  String formatElapsed([DateTime? now]) {
    final current = now ?? DateTime.now();
    var secs = current.difference(startedAt).inSeconds;
    if (secs < 0) secs = 0;
    final hours = secs ~/ 3600;
    final minutes = (secs % 3600) ~/ 60;
    final seconds = secs % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$mm:$ss';
    }
    return '$mm:$ss';
  }
}

/// Tracks active outgoing remote desktop sessions across all subwindows so the
/// external Home Window can display live status, elapsed duration, and one-click
/// focus / disconnect controls (mirroring UU Remote's home active-session state).
class ActiveRemoteSessionStore extends ChangeNotifier {
  ActiveRemoteSessionStore({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  static final ActiveRemoteSessionStore instance = ActiveRemoteSessionStore();

  final DateTime Function() _clock;
  final Map<int, List<String>> _peersByWindow = <int, List<String>>{};
  final Map<String, DateTime> _startedAtByKey = <String, DateTime>{};
  List<ActiveRemoteSession> _cachedSessions = const <ActiveRemoteSession>[];

  List<ActiveRemoteSession> get sessions => _cachedSessions;
  bool get hasAny => _cachedSessions.isNotEmpty;
  int get count => _cachedSessions.length;

  /// Updates the active peer IDs hosted by a specific remote desktop [windowId].
  void updateWindowPeers(int windowId, Iterable<String> peerIds) {
    final cleaned = <String>[];
    final seen = <String>{};
    for (final raw in peerIds) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      final key = SmartRouteClassifier.normalizeInput(trimmed).toLowerCase();
      if (key.isEmpty || seen.contains(key)) continue;
      seen.add(key);
      cleaned.add(trimmed);
    }

    final existing = _peersByWindow[windowId];
    if (existing != null && listEquals(existing, cleaned)) {
      return;
    }

    if (cleaned.isEmpty) {
      if (_peersByWindow.remove(windowId) == null) {
        return;
      }
    } else {
      _peersByWindow[windowId] = cleaned;
    }
    _rebuildAndNotify();
  }

  /// Removes all tracked sessions owned by [windowId] when that window closes
  /// or hides.
  void clearWindow(int windowId) {
    if (_peersByWindow.remove(windowId) == null) return;
    _rebuildAndNotify();
  }

  /// Removes a single [peerId] optimistically (e.g., right after requesting a
  /// disconnect from the Home Window).
  void removePeer(String peerId) {
    final targetKey = SmartRouteClassifier.normalizeInput(peerId).toLowerCase();
    if (targetKey.isEmpty) return;
    var changed = false;
    final emptyWindows = <int>[];
    for (final entry in _peersByWindow.entries) {
      final before = entry.value.length;
      entry.value.removeWhere((p) =>
          SmartRouteClassifier.normalizeInput(p).toLowerCase() == targetKey);
      if (entry.value.length != before) {
        changed = true;
      }
      if (entry.value.isEmpty) {
        emptyWindows.add(entry.key);
      }
    }
    for (final wId in emptyWindows) {
      _peersByWindow.remove(wId);
    }
    if (changed) {
      _rebuildAndNotify();
    }
  }

  /// Replaces the entire multi-window snapshot (used during periodic / focus
  /// reconciliation with active remote subwindows).
  void reconcileWindowSnapshots(Map<int, List<String>> snapshots) {
    final next = <int, List<String>>{};
    for (final entry in snapshots.entries) {
      final cleaned = <String>[];
      final seen = <String>{};
      for (final raw in entry.value) {
        final trimmed = raw.trim();
        if (trimmed.isEmpty) continue;
        final key = SmartRouteClassifier.normalizeInput(trimmed).toLowerCase();
        if (key.isEmpty || seen.contains(key)) continue;
        seen.add(key);
        cleaned.add(trimmed);
      }
      if (cleaned.isNotEmpty) {
        next[entry.key] = cleaned;
      }
    }

    if (_mapsEqual(_peersByWindow, next)) {
      return;
    }
    _peersByWindow
      ..clear()
      ..addAll(next);
    _rebuildAndNotify();
  }

  /// Clears all state (mainly for unit tests).
  void clearAll() {
    if (_peersByWindow.isEmpty && _startedAtByKey.isEmpty) return;
    _peersByWindow.clear();
    _startedAtByKey.clear();
    _cachedSessions = const <ActiveRemoteSession>[];
    notifyListeners();
  }

  /// Returns the active session matching any configured route of [device].
  ActiveRemoteSession? matchDevice(SmartDevice device) {
    for (final session in _cachedSessions) {
      if (device.matchesAddress(session.peerId)) {
        return session;
      }
    }
    return null;
  }

  /// Returns the active session matching a raw [peerId] / IPv4 address.
  ActiveRemoteSession? matchPeerId(String peerId) {
    final key = SmartRouteClassifier.normalizeInput(peerId).toLowerCase();
    if (key.isEmpty) return null;
    for (final session in _cachedSessions) {
      if (session.normalizedPeerId == key) {
        return session;
      }
    }
    return null;
  }

  /// Identifies which configured route of [device] is carrying [session].
  SmartRouteKind? matchedRouteKind(
    SmartDevice device,
    ActiveRemoteSession? session,
  ) {
    if (session == null) return null;
    final key = session.normalizedPeerId;
    if (key.isEmpty) return null;
    if (SmartRouteClassifier.normalizeInput(device.lanAddress).toLowerCase() ==
        key) {
      return SmartRouteKind.lan;
    }
    if (SmartRouteClassifier.normalizeInput(device.tailscaleAddress)
            .toLowerCase() ==
        key) {
      return SmartRouteKind.tailscale;
    }
    if (SmartRouteClassifier.normalizeInput(device.rustdeskId).toLowerCase() ==
        key) {
      return SmartRouteKind.rustdeskId;
    }
    return null;
  }

  /// Returns active sessions that do not match any saved [SmartDevice]
  /// (e.g., temporary connections started via "远程协助").
  List<ActiveRemoteSession> unmatchedSessions(List<SmartDevice> devices) {
    if (_cachedSessions.isEmpty) return const <ActiveRemoteSession>[];
    return _cachedSessions
        .where((s) => !devices.any((d) => d.matchesAddress(s.peerId)))
        .toList(growable: false);
  }

  void _rebuildAndNotify() {
    final now = _clock();
    final activeKeys = <String>{};
    final built = <ActiveRemoteSession>[];
    final sortedWindowIds = _peersByWindow.keys.toList()..sort();

    for (final windowId in sortedWindowIds) {
      final peers = _peersByWindow[windowId] ?? const <String>[];
      for (final peer in peers) {
        final key = SmartRouteClassifier.normalizeInput(peer).toLowerCase();
        if (key.isEmpty || activeKeys.contains(key)) continue;
        activeKeys.add(key);
        final startedAt = _startedAtByKey.putIfAbsent(key, () => now);
        built.add(ActiveRemoteSession(
          peerId: peer,
          windowId: windowId,
          startedAt: startedAt,
        ));
      }
    }

    _startedAtByKey.removeWhere((key, _) => !activeKeys.contains(key));
    _cachedSessions = List<ActiveRemoteSession>.unmodifiable(built);
    notifyListeners();
  }

  static bool _mapsEqual(
    Map<int, List<String>> a,
    Map<int, List<String>> b,
  ) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      final other = b[entry.key];
      if (other == null || !listEquals(entry.value, other)) {
        return false;
      }
    }
    return true;
  }
}
