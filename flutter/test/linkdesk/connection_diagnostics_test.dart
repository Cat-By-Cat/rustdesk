import 'package:flutter/material.dart';
import 'package:flutter_hbb/linkdesk/connection_diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('diagnoseConnectionError', () {
    test('highlights Fake-IP DNS takeover on rendezvous failure', () {
      final withFakeIp = diagnoseConnectionError(
        title: 'Connection Error',
        rawText: 'Failed to connect to rendezvous server',
        fakeIpDetected: true,
      );
      expect(withFakeIp, contains('Fake-IP'));

      final normal = diagnoseConnectionError(
        title: 'Connection Error',
        rawText: 'Failed to connect via relay server',
        fakeIpDetected: false,
      );
      expect(normal, contains('局域网'));
    });

    test('diagnoses refused direct IP, offline peer, timeout, and login gate',
        () {
      expect(
        diagnoseConnectionError(
          title: 'Connection Error',
          rawText: 'No connection could be made (os error 10061)',
        ),
        contains('21118'),
      );
      expect(
        diagnoseConnectionError(
          title: 'Connection Error',
          rawText: 'Remote desktop is offline',
        ),
        contains('WoL'),
      );
      expect(
        diagnoseConnectionError(
          title: 'Connection Error',
          rawText: 'deadline has elapsed',
        ),
        contains('超时'),
      );
      expect(
        diagnoseConnectionError(
          title: 'Connection Error',
          rawText: 'Login required for public server',
        ),
        contains('登录'),
      );
      expect(
        diagnoseConnectionError(
          title: 'Connection Error',
          rawText: 'Screen Recording permission required',
        ),
        contains('屏幕录制'),
      );
      expect(
        diagnoseConnectionError(
          title: 'Connection Error',
          rawText: 'ID does not exist',
        ),
        contains('核对设备 ID'),
      );
    });

    test('returns null for unrelated / non-diagnostic text', () {
      expect(
        diagnoseConnectionError(title: 'Notice', rawText: 'Saved successfully'),
        isNull,
      );
      expect(
        diagnoseConnectionError(title: '', rawText: ''),
        isNull,
      );
    });

    testWidgets('buildConnectionErrorHintBanner renders cleanly in light & dark',
        (tester) async {
      for (final theme in [ThemeData.light(), ThemeData.dark()]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => buildConnectionErrorHintBanner(
                  ctx,
                  '请确认对方已开启「允许 IP 直接访问」，且防火墙放行 TCP 21118 端口',
                ),
              ),
            ),
          ),
        );
        expect(find.textContaining('21118'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });
}
