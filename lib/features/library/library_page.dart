import 'package:flutter/material.dart';
import 'package:just_video_core/just_video_core.dart' hide Clip;

import '../../app/services.dart';
import '../../app/theme.dart';
import '../../data/app_settings.dart';
import '../../data/project_repository.dart';
import '../../widgets/thumbnail_image.dart';
import '../editor/editor_page.dart';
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
    final preset = await showModalBottomSheet<AspectPreset>(context: context, builder: (_) => const _AspectSheet());
    if (preset == null || !mounted) return;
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
      body: SafeArea(
        child: FutureBuilder<List<ProjectSummary>>(
          future: _projects,
          builder: (context, snapshot) {
            final projects = snapshot.data ?? const [];
            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 8, 8),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Just Video Editor',
                            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -0.5),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Import project (.jvp)',
                          onPressed: _import,
                          icon: const Icon(Icons.file_open_outlined),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                  sliver: SliverToBoxAdapter(child: _NewProjectCard(onTap: _newProject)),
                ),
                SliverToBoxAdapter(
                  child: FutureBuilder<List<ProjectSummary>>(
                    future: _templates,
                    builder: (context, snapshot) {
                      final templates = snapshot.data ?? const [];
                      if (templates.isEmpty) return const SizedBox.shrink();
                      return _TemplateStrip(
                        templates: templates,
                        onUse: _useTemplate,
                        onShare: (t) => _actions.exportBundle(t.id, BundleTarget.share, template: true),
                        onDelete: _actions.deleteTemplate,
                      );
                    },
                  ),
                ),
                if (projects.isNotEmpty)
                  const SliverPadding(
                    padding: EdgeInsets.fromLTRB(20, 4, 20, 12),
                    sliver: SliverToBoxAdapter(
                      child: Text('Projects', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    ),
                  ),
                if (snapshot.connectionState == ConnectionState.done && projects.isEmpty)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Text('No projects yet', style: TextStyle(color: Palette.textMuted)),
                    ),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                  sliver: SliverGrid(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 220,
                      mainAxisSpacing: 16,
                      crossAxisSpacing: 16,
                      childAspectRatio: 0.78,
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
        ),
      ),
    );
  }
}

class _NewProjectCard extends StatelessWidget {
  const _NewProjectCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Ink(
          height: 120,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF7C5CFF), Color(0xFF3B82F6)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: const Row(
            children: [
              SizedBox(width: 24),
              CircleAvatar(
                radius: 26,
                backgroundColor: Colors.white24,
                child: Icon(Icons.add, size: 30, color: Colors.white),
              ),
              SizedBox(width: 18),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'New project',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                  SizedBox(height: 4),
                  Text('Pick a canvas and start editing', style: TextStyle(color: Colors.white70)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProjectCard extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final modified = DateTime.fromMillisecondsSinceEpoch(project.modifiedAtMs);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ThumbnailImage(
                    uri: project.coverUri,
                    timeUs: project.coverTimeUs,
                    placeholder: const ColoredBox(
                      color: Palette.surfaceHigh,
                      child: Center(child: Icon(Icons.video_library_outlined, color: Palette.textMuted, size: 36)),
                    ),
                  ),
                  Positioned(right: 8, bottom: 8, child: _Badge(formatClock(project.durationUs))),
                  Positioned(left: 8, bottom: 8, child: _Badge(_aspectLabel(project.width, project.height))),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      project.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      '${modified.year}-${_two(modified.month)}-${_two(modified.day)} ${_two(modified.hour)}:${_two(modified.minute)}',
                      style: const TextStyle(color: Palette.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, size: 20),
                onSelected: (v) => switch (v) {
                  'rename' => onRename(),
                  'duplicate' => onDuplicate(),
                  'delete' => onDelete(),
                  'share' => onShare(),
                  'download' => onDownload(),
                  'template' => onTemplate(),
                  _ => null,
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('Rename')),
                  PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
                  PopupMenuItem(value: 'template', child: Text('Save as template')),
                  PopupMenuDivider(),
                  PopupMenuItem(value: 'share', child: Text('Share project file')),
                  PopupMenuItem(value: 'download', child: Text('Save project file to Downloads')),
                  PopupMenuDivider(),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  static String _aspectLabel(int w, int h) {
    for (final p in AspectPreset.values) {
      if ((p.ratio - w / h).abs() < 0.01) return p.label;
    }
    return '${w}x$h';
  }
}

/// Templates in a horizontal strip: tap to start a project from one.
class _TemplateStrip extends StatelessWidget {
  const _TemplateStrip({required this.templates, required this.onUse, required this.onShare, required this.onDelete});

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
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: Row(
            children: [
              const Text('Templates', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(width: 8),
              Text('Tap to use · hold for more', style: TextStyle(fontSize: 12, color: Palette.textMuted)),
            ],
          ),
        ),
        SizedBox(
          height: 150,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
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
                                placeholder: const ColoredBox(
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
    final choice = await showModalBottomSheet<String>(
      context: context,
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
      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
      child: Text(text, style: const TextStyle(fontSize: 11, fontFeatures: [FontFeature.tabularFigures()])),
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
            const Text('You can change this later.', style: TextStyle(color: Palette.textMuted)),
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
                    border: Border.all(color: Colors.white70, width: 2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(preset.label, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(
              _hints[preset] ?? '',
              style: const TextStyle(fontSize: 10, color: Palette.textMuted),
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
