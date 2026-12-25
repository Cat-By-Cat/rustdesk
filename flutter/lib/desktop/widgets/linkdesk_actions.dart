import 'package:flutter/material.dart';

/// Keeps the session actions tied to the same ID and native connection flow.
/// The host owns validation, focus, the overflow menu and session creation.
class LinkDeskActions extends StatelessWidget {
  const LinkDeskActions({
    super.key,
    required this.connectLabel,
    required this.fileLabel,
    required this.approvalLabel,
    required this.onDesktop,
    required this.onFiles,
    required this.onApproval,
    required this.more,
  });

  final String connectLabel, fileLabel, approvalLabel;
  final VoidCallback onDesktop, onFiles, onApproval;
  final Widget more;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth < 350;
      Widget action(String title, IconData icon, VoidCallback callback,
          {bool primary = false}) {
        final style = ButtonStyle(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
          padding: WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: compact ? 4 : 12)),
          shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
        );
        final child = Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 17),
            if (!compact || primary) ...[
              const SizedBox(width: 6),
              Flexible(
                child:
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ],
          ],
        );
        return Expanded(
          flex: primary && compact ? 2 : 1,
          child: Tooltip(
            message: title,
            child: primary
                ? ElevatedButton(
                    onPressed: callback, style: style, child: child)
                : OutlinedButton(
                    onPressed: callback, style: style, child: child),
          ),
        );
      }

      return Row(children: [
        action(connectLabel, Icons.desktop_windows_outlined, onDesktop,
            primary: true),
        const SizedBox(width: 8),
        action(fileLabel, Icons.folder_open_rounded, onFiles),
        const SizedBox(width: 8),
        action(approvalLabel, Icons.person_add_alt_1_outlined, onApproval),
        const SizedBox(width: 8),
        more,
      ]);
    });
  }
}
