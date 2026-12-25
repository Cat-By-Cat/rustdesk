import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/desktop/widgets/linkdesk_actions.dart';

void main() {
  for (final width in [242.0, 320.0, 530.0]) {
    testWidgets(
        'LinkDesk actions at width $width dispatch only the selected operation',
        (tester) async {
      final calls = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: LinkDeskActions(
                connectLabel: 'Connect',
                fileLabel: 'Transfer file',
                approvalLabel: 'Request approval',
                onDesktop: () => calls.add('desktop'),
                onFiles: () => calls.add('files'),
                onApproval: () => calls.add('approval'),
                more: SizedBox.square(
                  dimension: 32,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    icon: const Icon(Icons.more_horiz),
                    onPressed: () => calls.add('more'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
      expect(calls, isEmpty);
      for (final icon in [
        Icons.desktop_windows_outlined,
        Icons.folder_open_rounded,
        Icons.person_add_alt_1_outlined,
        Icons.more_horiz,
      ]) {
        await tester.tap(find.byIcon(icon));
        await tester.pumpAndSettle();
      }
      expect(calls, ['desktop', 'files', 'approval', 'more']);
      expect(tester.takeException(), isNull);
    });
  }
}
