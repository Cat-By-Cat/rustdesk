import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/linkdesk/remote_drop_transfer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('Remote drop transfer path & formatting helpers', () {
    test('resolves Desktop first and home fallback for Windows and POSIX', () {
      final win = resolveRemoteDropCandidates(
        r'C:\Users\Alice\',
        isRemoteWindows: true,
      );
      expect(win.length, 2);
      expect(win[0].label, '对方桌面');
      expect(win[0].path, r'C:\Users\Alice\Desktop');
      expect(win[1].label, '对方主目录');
      expect(win[1].path, r'C:\Users\Alice\');

      final mac = resolveRemoteDropCandidates(
        '/Users/alice',
        isRemoteWindows: false,
      );
      expect(mac[0].path, '/Users/alice/Desktop');
      expect(mac[1].path, '/Users/alice');

      expect(resolveRemoteDropCandidates('', isRemoteWindows: true), isEmpty);
    });

    test('builds common quick folders for file manager shortcuts', () {
      final folders = resolveCommonQuickFolders(
        r'C:\Users\Bob',
        isWindows: true,
      );
      expect(folders.map((f) => f.label), ['主目录', '桌面', '下载', '文档']);
      expect(folders[1].path, r'C:\Users\Bob\Desktop');
      expect(folders[2].path, r'C:\Users\Bob\Downloads');
      expect(folders[3].path, r'C:\Users\Bob\Documents');
    });

    test('buildLocalEntriesFromPaths classifies files and directories accurately',
        () async {
      final tmp = await Directory.systemTemp.createTemp('gdesk_drop_entries_');
      try {
        final file = File(p.join(tmp.path, 'report.pdf'));
        await file.writeAsBytes(List<int>.filled(2048, 7));
        final subDir = Directory(p.join(tmp.path, 'assets'));
        await subDir.create();

        final entries = buildLocalEntriesFromPaths([
          file.path,
          file.path, // duplicate should be ignored
          subDir.path,
          p.join(tmp.path, 'missing.txt'),
        ]);
        expect(entries.length, 2);
        expect(entries[0].name, 'report.pdf');
        expect(entries[0].isFile, isTrue);
        expect(entries[0].isDirectory, isFalse);
        expect(entries[0].size, 2048);

        expect(entries[1].name, 'assets');
        expect(entries[1].isDirectory, isTrue);
        expect(entries[1].isFile, isFalse);
      } finally {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      }
    });

    test('formats byte sizes and speeds cleanly', () {
      expect(formatTransferByteSize(512), '512 B');
      expect(formatTransferByteSize(2048), '2.00 KB');
      expect(formatTransferByteSize(5 * 1024 * 1024), '5.00 MB');
      expect(formatTransferSpeed(1024 * 1024), '1.00 MB/s');
      expect(formatTransferSpeed(0), '');
    });
  });

  group('RemoteDropHoverOverlay & RemoteDropProgressCard widgets', () {
    testWidgets('RemoteDropHoverOverlay renders clear everyday guidance',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: RemoteDropHoverOverlay(targetLabel: '对方桌面'),
          ),
        ),
      );
      expect(find.text('松开即可发送到对方电脑'), findsOneWidget);
      expect(find.textContaining('对方桌面'), findsOneWidget);
    });

    testWidgets(
        'RemoteDropProgressCard displays transferring, cancel, completed, and open-manager actions',
        (tester) async {
      var cancelled = false;
      var openedManager = false;
      var dismissed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RemoteDropProgressCard(
              snapshot: const DropTransferProgressSnapshot(
                phase: DropTransferPhase.transferring,
                itemCount: 3,
                firstItemName: 'design.fig',
                targetLabel: '对方桌面',
                progress: 0.45,
                speedBytesPerSec: 12 * 1024 * 1024,
              ),
              onCancel: () => cancelled = true,
              onOpenFileManager: () => openedManager = true,
              onDismiss: () => dismissed = true,
            ),
          ),
        ),
      );

      expect(find.text('正在发送至对方桌面 · 45%'), findsOneWidget);
      expect(find.textContaining('design.fig 等 3 项'), findsOneWidget);
      expect(find.textContaining('12.0 MB/s'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pump();
      expect(cancelled, isTrue);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RemoteDropProgressCard(
              snapshot: const DropTransferProgressSnapshot(
                phase: DropTransferPhase.completed,
                itemCount: 1,
                firstItemName: 'notes.txt',
                targetLabel: '对方桌面',
                progress: 1.0,
              ),
              onOpenFileManager: () => openedManager = true,
              onDismiss: () => dismissed = true,
            ),
          ),
        ),
      );

      expect(find.text('已发送至对方桌面'), findsOneWidget);
      await tester.tap(find.text('打开文件管理器 →'));
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      expect(openedManager, isTrue);
      expect(dismissed, isTrue);
    });
  });
}
