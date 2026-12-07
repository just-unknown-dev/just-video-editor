import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import 'beta_tag.dart';

/// One tab of an [EditorPanel].
class PanelTab {
  const PanelTab(this.title, this.builder, {this.actions, this.beta = false});

  final String title;
  final WidgetBuilder builder;

  /// Small buttons at the right of the header while this tab shows.
  final List<Widget> Function(BuildContext context)? actions;

  /// Marks a tab whose feature is still new with a [BetaTag].
  final bool beta;
}

/// A workspace panel: a header of tabs (the active one underlined in
/// coral) over the active tab's content, on a rounded surface.
class EditorPanel extends StatefulWidget {
  const EditorPanel({super.key, required this.tabs, required this.id, this.padded = false});

  final List<PanelTab> tabs;

  /// Remembers the chosen tab while the app runs.
  final String id;

  /// Pads the content (lists and forms); monitors and the timeline fill it.
  final bool padded;

  static final Map<String, String> _chosen = {};
  static final ValueNotifier<int> _changes = ValueNotifier(0);

  /// Brings the tab titled [title] of panel [id] to the front.
  static void show(String id, String title) {
    _chosen[id] = title;
    _changes.value++;
  }

  @override
  State<EditorPanel> createState() => _EditorPanelState();
}

class _EditorPanelState extends State<EditorPanel> {
  @override
  void initState() {
    super.initState();
    EditorPanel._changes.addListener(_changed);
  }

  @override
  void dispose() {
    EditorPanel._changes.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  int get _index {
    final chosen = EditorPanel._chosen[widget.id];
    final i = widget.tabs.indexWhere((t) => t.title == chosen);
    return i < 0 ? 0 : i;
  }

  @override
  Widget build(BuildContext context) {
    final tabs = widget.tabs;
    final active = tabs[_index];
    final text = Theme.of(context).textTheme;
    // A Material (not a coloured box) so list tiles and ink in the panel
    // paint their highlights on it.
    return Material(
      color: Palette.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: Palette.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 34,
            padding: const EdgeInsets.only(left: 4, right: 4),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: Palette.outline)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < tabs.length; i++)
                          _TabLabel(
                            title: tabs[i].title,
                            beta: tabs[i].beta,
                            selected: i == _index,
                            style: text.labelMedium!,
                            onTap: () => setState(() => EditorPanel._chosen[widget.id] = tabs[i].title),
                          ),
                      ],
                    ),
                  ),
                ),
                ...?active.actions?.call(context),
              ],
            ),
          ),
          Expanded(
            child: KeyedSubtree(
              key: ValueKey(active.title),
              child: widget.padded
                  ? Padding(padding: const EdgeInsets.only(top: 4), child: active.builder(context))
                  : active.builder(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabLabel extends StatefulWidget {
  const _TabLabel({
    required this.title,
    required this.beta,
    required this.selected,
    required this.style,
    required this.onTap,
  });

  final String title;
  final bool beta;
  final bool selected;
  final TextStyle style;
  final VoidCallback onTap;

  @override
  State<_TabLabel> createState() => _TabLabelState();
}

class _TabLabelState extends State<_TabLabel> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: selected ? Palette.accent : Colors.transparent, width: 2)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              Text(
                widget.title,
                style: widget.style.copyWith(
                  color: selected || _hover ? Palette.text : Palette.textMuted,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              if (widget.beta) const BetaTag(),
            ],
          ),
        ),
      ),
    );
  }
}

/// A compact icon button for panel headers and tool rows.
class PanelIconButton extends StatelessWidget {
  const PanelIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected = false,
    this.size = 18,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool selected;
  final double size;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    isSelected: selected,
    iconSize: size,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 30, height: 30),
    style: selected ? IconButton.styleFrom(backgroundColor: Palette.accentSoft) : null,
    icon: Icon(icon),
  );
}

/// A message filling an empty panel.
class PanelPlaceholder extends StatelessWidget {
  const PanelPlaceholder({super.key, required this.icon, required this.title, this.message});

  final IconData icon;
  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 28, color: Palette.textFaint),
            const SizedBox(height: 10),
            Text(title, style: text.titleSmall, textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: 4),
              Text(message!, style: text.bodySmall, textAlign: TextAlign.center),
            ],
          ],
        ),
      ),
    );
  }
}
