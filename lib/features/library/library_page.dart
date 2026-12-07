import 'package:just_video_engine/just_video_engine.dart' hide Clip;
import 'package:material_ui/material_ui.dart';

import '../../app/services.dart';
import '../../app/theme.dart';
import '../../data/app_settings.dart';
import '../../data/project_repository.dart';
import '../../widgets/adaptive_panel.dart';
import '../../widgets/beta_tag.dart';
import '../../widgets/theme_mode_button.dart';
import '../../widgets/thumbnail_image.dart';
import '../ai/ai_models_page.dart';
import '../editor/editor_page.dart';
import '../editor/workspace/editor_chrome.dart' show BrandMark;
import 'library_actions.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  final _repository = service<ProjectRepository>();
  late Future<List<ProjectSummary>> _projects = _repository.list();
  late Future<List<ProjectSummary>> _templates = _repository.listTemplates();
  late final _actions = LibraryActions(context);

  @override
  void initState() {
    super.initState();
    _repository.revision.addListener(_refresh);
  }

  @override
  void dispose() {
    _repository.revision.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    final next = _repository.list();
    final templates = _repository.listTemplates();
    setState(() {
      _projects = next;
      _templates = templates;
    });
  }

  Future<void> _newProject() async {
    final preset = await showAdaptivePanel<AspectPreset>(
      context,
      title: 'New project',
      maxWidth: 640,
      builder: (_) => const _AspectSheet(),
    );
    if (preset == null || !mounted) return;
    await _create(preset);
  }

  /// A new project on a [preset] canvas, opened straight away.
  Future<void> _create(AspectPreset preset) async {
    service<AppSettings>().defaultAspect.value = preset;
    final count = (await _repository.list()).length;
    final project = _repository.create(name: 'Project ${count + 1}', settings: ProjectSettings.forPreset(preset));
    await _repository.save(project);
    if (mounted) await _open(project);
  }

  Future<void> _openById(String id) async {
    final project = await _repository.load(id);
    if (project == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Project could not be opened')));
      }
      return;
    }
    await _open(project);
  }

  Future<void> _open(Project project) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => EditorPage(project: project)));
    _refresh();
  }

  Future<void> _import() async {
    final imported = await _actions.importBundle();
    if (imported != null && !imported.template && mounted) await _openById(imported.id);
  }

  Future<void> _useTemplate(ProjectSummary t) async {
    final project = await _actions.useTemplate(t);
    if (project != null && mounted) await _open(project);
  }

  Future<void> _rename(ProjectSummary p) async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => RenameDialog(initial: p.name),
    );
    if (name != null && name.trim().isNotEmpty) await _repository.rename(p.id, name.trim());
  }

  Future<void> _delete(ProjectSummary p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete project?'),
        content: Text('"${p.name}" will be removed. Your media files are not touched.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Palette.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _repository.delete(p.id);
      await _actions.cleanUp();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Palette.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 840;
            final content = _content(context, wide: wide);
            if (!wide) return content;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Sidebar(onNew: _newProject, onImport: _import),
                Expanded(child: content),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _content(BuildContext context, {required bool wide}) {
    final text = Theme.of(context).textTheme;
    final pad = wide ? 32.0 : 16.0;
    return FutureBuilder<List<ProjectSummary>>(
      future: _projects,
      builder: (context, snapshot) {
        final projects = snapshot.data ?? const [];
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, wide ? 28 : 14, wide ? pad : 4, 0),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    if (!wide) ...[const BrandMark(size: 26), const SizedBox(width: 10)],
                    Expanded(child: Text(wide ? 'Home' : 'Just Video Editor', style: text.headlineSmall)),
                    if (!wide) ...[
                      IconButton(
                        tooltip: 'Import project (.jvp)',
                        onPressed: _import,
                        icon: const Icon(Icons.file_open_outlined),
                      ),
                      IconButton(
                        tooltip: 'AI video models (beta)',
                        onPressed: () => AiModelsPage.open(context),
                        icon: const BetaBadge(child: Icon(Icons.movie_creation_outlined)),
                      ),
                      const ThemeModeButton(),
                    ],
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, wide ? 20 : 14, pad, 8),
              sliver: SliverToBoxAdapter(
                child: _QuickStart(onPreset: _create, onMore: _newProject, wide: wide),
              ),
            ),
            SliverToBoxAdapter(
              child: FutureBuilder<List<ProjectSummary>>(
                future: _templates,
                builder: (context, snapshot) {
                  final templates = snapshot.data ?? const [];
                  if (templates.isEmpty) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: _TemplateStrip(
                      padding: pad,
                      templates: templates,
                      onUse: _useTemplate,
                      onShare: (t) => _actions.exportBundle(t.id, BundleTarget.share, template: true),
                      onDelete: _actions.deleteTemplate,
                    ),
                  );
                },
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, 26, pad, 12),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Text('Recent projects', style: text.titleMedium),
                    const SizedBox(width: 8),
                    if (projects.isNotEmpty) Text('${projects.length}', style: text.bodySmall),
                  ],
                ),
              ),
            ),
            if (snapshot.connectionState == ConnectionState.done && projects.isEmpty)
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: pad),
                sliver: SliverToBoxAdapter(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                    decoration: BoxDecoration(
                      color: Palette.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Palette.outline),
                    ),
                    child: Column(
                      children: [
                        Icon(Icons.movie_creation_outlined, size: 34, color: Palette.textFaint),
                        const SizedBox(height: 10),
                        Text('Start your first project', style: text.titleMedium),
                        const SizedBox(height: 4),
                        Text('Pick a canvas above, or import a project file.', style: text.bodySmall),
                      ],
                    ),
                  ),
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, 0, pad, 32),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: wide ? 260 : 200,
                  mainAxisSpacing: 18,
                  crossAxisSpacing: 16,
                  childAspectRatio: 0.92,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, i) => _ProjectCard(
                    project: projects[i],
                    onOpen: () => _openById(projects[i].id),
                    onRename: () => _rename(projects[i]),
                    onDuplicate: () => _repository.duplicate(projects[i].id),
                    onDelete: () => _delete(projects[i]),
                    onShare: () => _actions.exportBundle(projects[i].id, BundleTarget.share),
                    onDownload: () => _actions.exportBundle(projects[i].id, BundleTarget.downloads),
                    onTemplate: () => _actions.saveAsTemplate(projects[i]),
                  ),
                  childCount: projects.length,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Wide screens: the brand, the main actions and the theme.
class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.onNew, required this.onImport});

  final VoidCallback onNew;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // A Material (not a coloured box) so the Home tile shows its highlight.
    return Material(
      color: Palette.surface,
      child: Container(
        width: 232,
        padding: const EdgeInsets.fromLTRB(16, 22, 16, 16),
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: Palette.outline)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const BrandMark(size: 30),
                const SizedBox(width: 10),
                Expanded(child: Text('Just Video\nEditor', style: text.titleSmall?.copyWith(height: 1.15))),
              ],
            ),
            const SizedBox(height: 28),
            FilledButton.icon(
              onPressed: onNew,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('New project'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onImport,
              icon: const Icon(Icons.file_open_outlined, size: 18),
              label: const Text('Import project'),
            ),
            const SizedBox(height: 20),
            ListTile(
              selected: true,
              leading: const Icon(Icons.home_outlined, size: 20),
              title: const Text('Home'),
              onTap: () {},
            ),
            ListTile(
              leading: const Icon(Icons.movie_creation_outlined, size: 20),
              title: const Row(
                spacing: 8,
                children: [
                  Flexible(child: Text('AI video models', overflow: TextOverflow.ellipsis)),
                  BetaTag(),
                ],
              ),
              onTap: () => AiModelsPage.open(context),
            ),
            const Spacer(),
            Row(
              children: [
                Expanded(child: Text('Theme', style: text.bodySmall)),
                const ThemeModeButton(),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One-click new projects for the common canvas shapes.
class _QuickStart extends StatelessWidget {
  const _QuickStart({required this.onPreset, required this.onMore, required this.wide});

  final ValueChanged<AspectPreset> onPreset;
  final VoidCallback onMore;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Palette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Palette.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: Palette.accent, borderRadius: BorderRadius.circular(8)),
                child: Icon(Icons.add, color: Palette.onAccent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('New project', style: text.titleMedium),
                    Text('Pick a canvas to start editing', style: text.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final preset in AspectPreset.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: AspectTile(preset: preset, onTap: () => onPreset(preset)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProjectCard extends StatefulWidget {
  const _ProjectCard({
    required this.project,
    required this.onOpen,
    required this.onRename,
    required this.onDuplicate,
    required this.onDelete,
    required this.onShare,
    required this.onDownload,
    required this.onTemplate,
  });

  final ProjectSummary project;
  final VoidCallback onOpen;
  final VoidCallback onRename;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;
  final VoidCallback onShare;
  final VoidCallback onDownload;
  final VoidCallback onTemplate;

  @override
  State<_ProjectCard> createState() => _ProjectCardState();
}

class _ProjectCardState extends State<_ProjectCard> {
  bool _hover = false;

  static String _ago(int ms) {
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (d.inMinutes < 1) return 'Edited just now';
    if (d.inHours < 1) return 'Edited ${d.inMinutes} min ago';
    if (d.inDays < 1) return 'Edited ${d.inHours} h ago';
    if (d.inDays < 30) return 'Edited ${d.inDays} d ago';
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    return 'Edited ${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
  }

  static String _aspectLabel(int w, int h) {
    for (final p in AspectPreset.values) {
      if ((p.ratio - w / h).abs() < 0.01) return p.label;
    }
    return '${w}x$h';
  }

  @override
  Widget build(BuildContext context) {
    final project = widget.project;
    final text = Theme.of(context).textTheme;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onOpen,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          decoration: BoxDecoration(
            color: Palette.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _hover ? Palette.accent : Palette.outline, width: _hover ? 1.5 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color: Palette.monitor,
                      child: ThumbnailImage(
                        uri: project.coverUri,
                        timeUs: project.coverTimeUs,
                        placeholder: Center(
                          child: Icon(Icons.video_library_outlined, color: Palette.textFaint, size: 32),
                        ),
                      ),
                    ),
                    Positioned(right: 8, bottom: 8, child: _Badge(formatClock(project.durationUs))),
                    Positioned(left: 8, bottom: 8, child: _Badge(_aspectLabel(project.width, project.height))),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 2, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(project.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleSmall),
                          const SizedBox(height: 2),
                          Text(_ago(project.modifiedAtMs), style: text.bodySmall),
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Project actions',
                      icon: const Icon(Icons.more_horiz, size: 20),
                      onSelected: (v) => switch (v) {
                        'open' => widget.onOpen(),
                        'rename' => widget.onRename(),
                        'duplicate' => widget.onDuplicate(),
                        'delete' => widget.onDelete(),
                        'share' => widget.onShare(),
                        'download' => widget.onDownload(),
                        'template' => widget.onTemplate(),
                        _ => null,
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: 'open', child: Text('Open')),
                        const PopupMenuItem(value: 'rename', child: Text('Rename')),
                        const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
                        const PopupMenuItem(value: 'template', child: Text('Save as template')),
                        const PopupMenuDivider(),
                        const PopupMenuItem(value: 'share', child: Text('Share project file')),
                        const PopupMenuItem(value: 'download', child: Text('Save project file to Downloads')),
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text('Delete', style: TextStyle(color: Palette.danger)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Templates in a horizontal strip: tap to start a project from one.
class _TemplateStrip extends StatelessWidget {
  const _TemplateStrip({
    required this.templates,
    required this.onUse,
    required this.onShare,
    required this.onDelete,
    this.padding = 20,
  });

  final double padding;

  final List<ProjectSummary> templates;
  final ValueChanged<ProjectSummary> onUse;
  final ValueChanged<ProjectSummary> onShare;
  final ValueChanged<ProjectSummary> onDelete;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(padding, 0, padding, 10),
          child: Row(
            children: [
              Text('Templates', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(width: 8),
              Text('Tap to use · hold for more', style: TextStyle(fontSize: 12, color: Palette.textMuted)),
            ],
          ),
        ),
        SizedBox(
          height: 150,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: padding),
            itemCount: templates.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final t = templates[i];
              return SizedBox(
                width: 104,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onUse(t),
                  onLongPress: () => _menu(context, t),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ThumbnailImage(
                                uri: t.coverUri,
                                timeUs: t.coverTimeUs,
                                placeholder: ColoredBox(
                                  color: Palette.surfaceHigh,
                                  child: Center(
                                    child: Icon(Icons.dashboard_customize_outlined, color: Palette.textMuted),
                                  ),
                                ),
                              ),
                              Positioned(right: 6, bottom: 6, child: _Badge(formatClock(t.durationUs))),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Future<void> _menu(BuildContext context, ProjectSummary t) async {
    final choice = await showAdaptivePanel<String>(
      context,
      title: t.name,
      maxWidth: 400,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.play_circle_outline),
              title: const Text('Use template'),
              onTap: () => Navigator.pop(context, 'use'),
            ),
            ListTile(
              leading: const Icon(Icons.share_outlined),
              title: const Text('Share template file'),
              onTap: () => Navigator.pop(context, 'share'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Delete template'),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    switch (choice) {
      case 'use':
        onUse(t);
      case 'share':
        onShare(t);
      case 'delete':
        onDelete(t);
    }
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(5)),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          color: Colors.white,
          fontWeight: FontWeight.w500,
          fontFeatures: tabularFigures,
        ),
      ),
    );
  }
}

class _AspectSheet extends StatelessWidget {
  const _AspectSheet();

  @override
  Widget build(BuildContext context) {
    final current = service<AppSettings>().defaultAspect.value;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Canvas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text('You can change this later.', style: TextStyle(color: Palette.textMuted)),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final preset in AspectPreset.values)
                  AspectTile(preset: preset, selected: preset == current, onTap: () => Navigator.pop(context, preset)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A small proportional rectangle with the ratio label.
class AspectTile extends StatelessWidget {
  const AspectTile({super.key, required this.preset, required this.onTap, this.selected = false});

  final AspectPreset preset;
  final VoidCallback onTap;
  final bool selected;

  static const _hints = {
    AspectPreset.portrait9x16: 'Reels, Shorts, TikTok',
    AspectPreset.landscape16x9: 'YouTube',
    AspectPreset.square1x1: 'Feed',
    AspectPreset.portrait4x5: 'Instagram',
    AspectPreset.classic4x3: 'Classic',
    AspectPreset.cinema21x9: 'Cinema',
  };

  @override
  Widget build(BuildContext context) {
    const box = 44.0;
    final w = preset.ratio >= 1 ? box : box * preset.ratio;
    final h = preset.ratio >= 1 ? box / preset.ratio : box;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 100,
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: selected ? Palette.accentSoft : Palette.surfaceHigh,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? Palette.accent : Colors.transparent),
        ),
        child: Column(
          children: [
            SizedBox(
              height: box,
              child: Center(
                child: Container(
                  width: w,
                  height: h,
                  decoration: BoxDecoration(
                    border: Border.all(color: selected ? Palette.accentText : Palette.textMuted, width: 2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(preset.label, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(
              _hints[preset] ?? '',
              style: TextStyle(fontSize: 10, color: Palette.textMuted),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class RenameDialog extends StatefulWidget {
  const RenameDialog({super.key, required this.initial});

  final String initial;

  @override
  State<RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<RenameDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename'),
      content: TextField(controller: _text, autofocus: true, onSubmitted: (v) => Navigator.pop(context, v)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, _text.text), child: const Text('Save')),
      ],
    );
  }
}
