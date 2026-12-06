import 'package:just_signals/just_signals.dart';
import 'package:just_video_engine/just_video_engine.dart' hide Clip;
import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../app/theme.dart';
import '../../../data/app_settings.dart';
import '../../export/export_sheet.dart';
import '../../library/library_page.dart' show RenameDialog;
import '../editor_controller.dart';
import '../shortcuts/shortcuts_dialog.dart';

/// The editor's workspaces on wide screens: each arranges the panels for one
/// kind of work, as Premiere Pro's workspaces do.
enum Workspace {
  edit('Edit', Icons.view_quilt_outlined),
  colour('Colour', Icons.palette_outlined),
  audio('Audio', Icons.graphic_eq),
  effects('Effects', Icons.auto_awesome_outlined),
  captions('Captions', Icons.closed_caption_outlined);

  const Workspace(this.label, this.icon);

  final String label;
  final IconData icon;

  static Workspace byName(String name) => values.firstWhere((w) => w.name == name, orElse: () => edit);
}

/// The logo's four tiles.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 22});

  final double size;

  @override
  Widget build(BuildContext context) =>
      Image.asset('assets/branding/logo.png', width: size, height: size, filterQuality: FilterQuality.medium);
}

Future<void> renameProject(BuildContext context, EditorController c) async {
  final name = await showDialog<String>(
    context: context,
    builder: (_) => RenameDialog(initial: c.current.name),
  );
  if (name != null) c.rename(name);
}

/// The project name; tap to rename.
class ProjectTitle extends StatelessWidget {
  const ProjectTitle({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return SignalBuilder<Project>(
      signal: controller.project,
      builder: (context, p, _) => Tooltip(
        message: 'Rename project',
        child: InkWell(
          onTap: () => renameProject(context, controller),
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Text(p.name, style: Theme.of(context).textTheme.titleSmall, overflow: TextOverflow.ellipsis),
          ),
        ),
      ),
    );
  }
}

class UndoRedoButtons extends StatelessWidget {
  const UndoRedoButtons({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return SignalBuilder<HistoryInfo>(
      signal: controller.history,
      builder: (context, h, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: h.undoLabel == null ? 'Undo (Ctrl+Z)' : 'Undo ${h.undoLabel} (Ctrl+Z)',
            onPressed: h.canUndo ? controller.undo : null,
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: h.redoLabel == null ? 'Redo (Ctrl+Shift+Z)' : 'Redo ${h.redoLabel} (Ctrl+Shift+Z)',
            onPressed: h.canRedo ? controller.redo : null,
            icon: const Icon(Icons.redo),
          ),
        ],
      ),
    );
  }
}

class ExportButton extends StatelessWidget {
  const ExportButton({super.key, required this.controller, this.compact = false});

  final EditorController controller;

  /// Text only (phone headers).
  final bool compact;

  Future<void> _export(BuildContext context) async {
    await controller.pause();
    await controller.save();
    if (context.mounted) await ExportSheet.show(context, controller.current, controller.compilePlan);
  }

  @override
  Widget build(BuildContext context) => compact
      ? FilledButton(onPressed: () => _export(context), child: const Text('Export'))
      : FilledButton.icon(
          onPressed: () => _export(context),
          icon: const Icon(Icons.file_upload_outlined, size: 18),
          label: const Text('Export'),
        );
}

/// A hairline progress bar while the editor is busy (importing, rendering).
class BusyIndicator extends StatelessWidget {
  const BusyIndicator({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return SignalBuilder<bool>(
      signal: controller.busy,
      builder: (context, busy, _) => busy ? const LinearProgressIndicator(minHeight: 2) : const SizedBox(height: 2),
    );
  }
}

/// Editor settings and tools that are not editing actions.
class EditorMoreMenu extends StatelessWidget {
  const EditorMoreMenu({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final proxies = controller.proxies;
    final settings = service<AppSettings>();
    return ListenableBuilder(
      listenable: Listenable.merge([proxies.enabled, proxies.making, settings.themeMode]),
      builder: (context, _) {
        final making = proxies.making.value;
        final progress = making.isEmpty ? null : making.values.fold<double>(0, (a, b) => a + b) / making.length;
        final mode = settings.themeMode.value;
        return PopupMenuButton<String>(
          tooltip: 'More',
          icon: Badge(isLabelVisible: making.isNotEmpty, smallSize: 8, child: const Icon(Icons.more_horiz)),
          onSelected: (v) {
            switch (v) {
              case 'proxies':
                proxies.enabled.value = !proxies.enabled.value;
              case 'shortcuts':
                ShortcutsDialog.show(context);
              case 'theme.system':
                settings.themeMode.value = ThemeMode.system;
              case 'theme.light':
                settings.themeMode.value = ThemeMode.light;
              case 'theme.dark':
                settings.themeMode.value = ThemeMode.dark;
            }
          },
          itemBuilder: (_) => [
            CheckedPopupMenuItem(
              value: 'proxies',
              checked: proxies.enabled.value,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Edit with proxies'),
                subtitle: Text(
                  progress != null
                      ? 'Making ${making.length} proxy file${making.length == 1 ? '' : 's'}… ${(progress * 100).round()}%'
                      : 'Smoother playback of large videos. Exports use the originals.',
                ),
              ),
            ),
            const PopupMenuItem(
              value: 'shortcuts',
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.keyboard_outlined),
                title: Text('Keyboard shortcuts'),
              ),
            ),
            const PopupMenuDivider(),
            for (final (value, label, icon, m) in [
              ('theme.system', 'Theme: as system', Icons.brightness_auto_outlined, ThemeMode.system),
              ('theme.light', 'Theme: light', Icons.light_mode_outlined, ThemeMode.light),
              ('theme.dark', 'Theme: dark', Icons.dark_mode_outlined, ThemeMode.dark),
            ])
              PopupMenuItem(
                value: value,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(icon),
                  title: Text(label),
                  trailing: mode == m ? Icon(Icons.check, size: 18, color: Palette.accentText) : null,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The workspace tabs in the header.
class WorkspaceSwitcher extends StatelessWidget {
  const WorkspaceSwitcher({super.key, required this.current, required this.onChanged, this.iconsOnly = false});

  final Workspace current;
  final ValueChanged<Workspace> onChanged;
  final bool iconsOnly;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme.labelMedium!;
    // A Material (not a coloured box) so the buttons' hover and press show.
    return Material(
      color: Palette.surfaceHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: Palette.outline),
      ),
      child: Container(
        height: 32,
        padding: const EdgeInsets.all(3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, w) in Workspace.values.indexed)
              Tooltip(
                message: '${w.label} workspace (Alt+${i + 1})',
                child: InkWell(
                  onTap: () => onChanged(w),
                  borderRadius: BorderRadius.circular(6),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: EdgeInsets.symmetric(horizontal: iconsOnly ? 8 : 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: w == current ? Palette.accent : Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: iconsOnly
                        ? Icon(w.icon, size: 16, color: w == current ? Palette.onAccent : Palette.textMuted)
                        : Text(
                            w.label,
                            style: text.copyWith(
                              color: w == current ? Palette.onAccent : Palette.textMuted,
                              fontWeight: w == current ? FontWeight.w600 : FontWeight.w500,
                            ),
                          ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
