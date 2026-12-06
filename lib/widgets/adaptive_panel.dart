import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';

/// Whether panels open as centred dialogs rather than bottom sheets: wide
/// windows and landscape screens, where a full-width sheet wastes space and
/// hides the picture.
bool prefersDialog(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return size.width >= 840 || (size.width > size.height && size.width >= 560);
}

/// Shows a panel: a centred [PanelDialog] on wide or landscape screens, a
/// bottom sheet on portrait phones. [title] heads the dialog.
Future<T?> showAdaptivePanel<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  String? title,
  double maxWidth = 560,
  bool scrollable = true,
  bool dismissible = true,
  Color? barrierColor,
}) {
  if (prefersDialog(context)) {
    return showDialog<T>(
      context: context,
      barrierDismissible: dismissible,
      barrierColor: barrierColor,
      builder: (context) => PanelDialog(
        title: title,
        maxWidth: maxWidth,
        scrollable: scrollable,
        closable: dismissible,
        child: Builder(builder: builder),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    isDismissible: dismissible,
    enableDrag: dismissible,
    barrierColor: barrierColor,
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
    // Panels head their own sections, so sheets carry no extra title.
    builder: (context) {
      final body = Builder(builder: builder);
      return SafeArea(child: scrollable ? SingleChildScrollView(child: body) : body);
    },
  );
}

/// A dialog with a title bar and a close button around panel content.
class PanelDialog extends StatelessWidget {
  const PanelDialog({
    super.key,
    required this.child,
    this.title,
    this.maxWidth = 560,
    this.scrollable = true,
    this.closable = true,
    this.actions,
  });

  final Widget child;
  final String? title;
  final double maxWidth;
  final bool scrollable;
  final bool closable;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final text = Theme.of(context).textTheme;
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: size.height * 0.88),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null || closable)
              Container(
                height: 48,
                padding: const EdgeInsets.only(left: 18, right: 6),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: Palette.outline)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(title ?? '', style: text.titleMedium, overflow: TextOverflow.ellipsis),
                    ),
                    if (closable)
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close, size: 18),
                      ),
                  ],
                ),
              ),
            Flexible(
              child: scrollable
                  ? SingleChildScrollView(padding: const EdgeInsets.only(bottom: 12), child: child)
                  : child,
            ),
            if (actions != null)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: Palette.outline)),
                ),
                child: Row(mainAxisAlignment: MainAxisAlignment.end, spacing: 8, children: actions!),
              ),
          ],
        ),
      ),
    );
  }
}
