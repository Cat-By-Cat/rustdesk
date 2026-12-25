import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/linkdesk/session_popover_host.dart';
import 'package:flutter_hbb/linkdesk/session_safety_dialogs.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingBinding extends Fake implements RustdeskImpl {
  final List<String> inputStrings = [];
  final List<String> inputKeys = [];
  int osPasswordCalls = 0;

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;

  @override
  String mainGetLocalOption({required String key, dynamic hint}) => '';

  @override
  String getLocalFlutterOption({required String k, dynamic hint}) => '';

  @override
  bool isDisableAb({dynamic hint}) => false;

  @override
  bool isDisableAccount({dynamic hint}) => false;

  @override
  bool isDisableGroupPanel({dynamic hint}) => false;

  @override
  Future<void> sessionInputString(
      {required SessionID sessionId,
      required String value,
      dynamic hint}) async {
    inputStrings.add(value);
  }

  @override
  Future<void> sessionInputKey(
      {required SessionID sessionId,
      required String name,
      required bool down,
      required bool press,
      required bool alt,
      required bool ctrl,
      required bool shift,
      required bool command,
      dynamic hint}) async {
    inputKeys.add(name);
  }

  @override
  Future<void> sessionInputOsPassword(
      {required SessionID sessionId,
      required String value,
      dynamic hint}) async {
    osPasswordCalls++;
  }
}

void main() {
  late _RecordingBinding fakeBinding;

  setUpAll(() async {
    isTest = true;
    fakeBinding = _RecordingBinding();
    platformFFI.setBindingForTesting(fakeBinding);
    await initGlobalFFI();
  });

  setUp(() {
    fakeBinding.inputStrings.clear();
    fakeBinding.inputKeys.clear();
    fakeBinding.osPasswordCalls = 0;
    LinkDeskPopoverState.isOpen.value = false;
  });

  test('summarizeSafeInputText flags newlines and long payloads accurately', () {
    final empty = summarizeSafeInputText('');
    expect(empty.charCount, 0);
    expect(empty.lineCount, 0);
    expect(empty.needsCaution, isFalse);

    final single = summarizeSafeInputText('hello123');
    expect(single.charCount, 8);
    expect(single.lineCount, 1);
    expect(single.hasNewlines, isFalse);
    expect(single.needsCaution, isFalse);

    final multi = summarizeSafeInputText('line1\r\nline2\nline3');
    expect(multi.lineCount, 3);
    expect(multi.hasNewlines, isTrue);
    expect(multi.needsCaution, isTrue);

    final longText = summarizeSafeInputText('a' * 205);
    expect(longText.isLong, isTrue);
    expect(longText.needsCaution, isTrue);
  });

  test('sendSafeRemoteText never invokes sessionInputOsPassword', () async {
    gFFI.ffiModel.pi.platform = kPeerPlatformWindows;
    await sendSafeRemoteText(gFFI, text: 'secret', pressEnter: false);
    expect(fakeBinding.inputStrings, ['secret']);
    expect(fakeBinding.inputKeys, isEmpty);
    expect(fakeBinding.osPasswordCalls, 0);

    await sendSafeRemoteText(gFFI, text: 'secret2', pressEnter: true);
    expect(fakeBinding.inputStrings, ['secret', 'secret2']);
    expect(fakeBinding.inputKeys, ['VK_RETURN']);
    expect(fakeBinding.osPasswordCalls, 0);
  });

  test('flushMacOSStuckLockModifiers releases modifiers only on macOS peers',
      () async {
    gFFI.ffiModel.pi.platform = kPeerPlatformWindows;
    await flushMacOSStuckLockModifiers(gFFI);
    expect(fakeBinding.inputKeys, isEmpty);

    gFFI.ffiModel.pi.platform = kPeerPlatformMacOS;
    await flushMacOSStuckLockModifiers(gFFI);
    expect(fakeBinding.inputKeys, kMacOSLockModifierResetKeys);

    fakeBinding.inputKeys.clear();
    await sendSafeRemoteText(gFFI, text: 'unlock123', pressEnter: true);
    expect(fakeBinding.inputStrings, ['unlock123']);
    expect(
      fakeBinding.inputKeys,
      [...kMacOSLockModifierResetKeys, 'VK_RETURN'],
    );
    expect(fakeBinding.osPasswordCalls, 0);
    gFFI.ffiModel.pi.platform = kPeerPlatformWindows;
  });

  testWidgets(
      'showLinkDeskSafeTypeTextDialog previews newlines, toggles mask/enter, and disposes cleanly',
      (tester) async {
    String? sentText;
    bool? sentEnter;
    late BuildContext capturedCtx;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (ctx) {
          capturedCtx = ctx;
          return const SizedBox.shrink();
        }),
      ),
    ));

    final future = showLinkDeskSafeTypeTextDialog(
      capturedCtx,
      ffi: gFFI,
      initialText: 'echo hi\nwhoami',
      onSendOverride: (text, pressEnter) async {
        sentText = text;
        sentEnter = pressEnter;
      },
    );
    await tester.pumpAndSettle();

    expect(LinkDeskPopoverState.isOpen.value, isTrue);
    expect(find.text('安全键入文本'), findsOneWidget);
    expect(find.text('含换行/回车'), findsOneWidget);

    // Toggle mask ON and Enter ON.
    final switches = find.byType(CupertinoSwitch);
    expect(switches, findsNWidgets(2));
    await tester.tap(switches.at(0));
    await tester.pumpAndSettle();
    final tf = tester.widget<TextField>(find.byType(TextField));
    expect(tf.obscureText, isTrue);

    await tester.tap(switches.at(1));
    await tester.pumpAndSettle();

    await tester.tap(find.text('确认键入'));
    await tester.pumpAndSettle();
    await future;

    expect(sentText, 'echo hi\nwhoami');
    expect(sentEnter, isTrue);
    expect(LinkDeskPopoverState.isOpen.value, isFalse);
    expect(fakeBinding.osPasswordCalls, 0);
  });

  testWidgets('showLinkDeskSessionConfirmDialog handles cancel and confirm',
      (tester) async {
    late BuildContext capturedCtx;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (ctx) {
          capturedCtx = ctx;
          return const SizedBox.shrink();
        }),
      ),
    ));

    final cancelFuture = showLinkDeskSessionConfirmDialog(
      capturedCtx,
      title: '锁定远端屏幕？',
      message: '测试提示',
      confirmLabel: '确认锁屏',
      destructive: true,
    );
    await tester.pumpAndSettle();
    expect(LinkDeskPopoverState.isOpen.value, isTrue);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await cancelFuture, isFalse);
    expect(LinkDeskPopoverState.isOpen.value, isFalse);

    final okFuture = showLinkDeskSessionConfirmDialog(
      capturedCtx,
      title: '锁定远端屏幕？',
      message: '测试提示',
      confirmLabel: '确认锁屏',
      destructive: true,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认锁屏'));
    await tester.pumpAndSettle();
    expect(await okFuture, isTrue);
    expect(LinkDeskPopoverState.isOpen.value, isFalse);
  });
}
