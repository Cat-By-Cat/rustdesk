import 'package:flutter_hbb/linkdesk/apple_theme.dart';
import 'package:flutter_hbb/linkdesk/latency_diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LatencyDiagnostics.analyze', () {
    test('reports 极速直连 with no warning hint on low-latency direct link', () {
      final d = LatencyDiagnostics.analyze(
        delayMs: 8,
        codecFormat: 'H265',
        isDirect: true,
      );
      expect(d.gradeLabel, '极速直连');
      expect(d.routeBadge, '直连');
      expect(d.gradeColor, LinkDeskSessionPalette.green);
      expect(d.hint, isNull);
    });

    test('advises direct route when relayed with elevated latency', () {
      final d = LatencyDiagnostics.analyze(
        delayMs: 130,
        codecFormat: 'H264',
        isDirect: false,
      );
      expect(d.gradeLabel, '延迟偏高');
      expect(d.routeBadge, '中继');
      expect(d.gradeColor, LinkDeskSessionPalette.red);
      expect(d.hint, contains('局域网直连'));
    });

    test('advises hardware codec on software/VP8 elevated delay', () {
      final d = LatencyDiagnostics.analyze(
        delayMs: 65,
        codecFormat: 'VP8',
        isDirect: true,
      );
      expect(d.gradeLabel, '良好');
      expect(d.hint, contains('硬件编解码'));
    });

    test('handles unknown delay gracefully', () {
      final d = LatencyDiagnostics.analyze(delayMs: null);
      expect(d.gradeLabel, '检测中');
      expect(d.hint, isNull);
    });
  });
}
