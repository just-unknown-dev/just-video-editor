import 'dart:async';

import 'package:just_video_core/just_video_core.dart' hide Clip;
import 'package:just_video_engine/just_video_engine.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/services.dart';
import '../../app/theme.dart';
import '../../data/project_bundles.dart';
import '../../data/project_repository.dart';

/// Where an exported bundle goes.
enum BundleTarget { share, downloads }

/// Library actions that move projects in and out of the app and between
/// projects and templates. Each reports progress and errors itself.
class LibraryActions {
  LibraryActions(this.context);

  final BuildContext context;

  ProjectRepository get _repository => service<ProjectRepository>();
  ProjectBundles get _bundles => service<ProjectBundles>();

  void _say(String message) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Writes project or template [id] as a `.jvp` bundle and shares or saves it.
  Future<void> exportBundle(String id, BundleTarget target, {bool template = false}) async {
    final project = await _repository.load(id);
    if (project == null || !context.mounted) return;
    final progress = ValueNotifier<double?>(null);
    final close = _showProgress('Packing “${project.name}”', progress);
    String? path;
    try {
      path = await _bundles.export(project, template: template, onProgress: (v) => progress.value = v);
      close();
      switch (target) {
        case BundleTarget.share:
          await _bundles.share(path, project.name);
        case BundleTarget.downloads:
          await _bundles.saveToDownloads(path, project.name);
          _say('Saved to Downloads/Just Video Editor');
      }
    } on Exception catch (e) {
      close();
      _say('Could not pack the project: ${_message(e)}');
    } finally {
      // A shared file must outlive the share sheet; the cache is cleared on
      // the next export instead.
      if (path != null && target == BundleTarget.downloads) unawaited(_bundles.discard(path));
      progress.dispose();
    }
  }

  /// Picks a `.jvp` file and adds it to the projects (or templates).
  /// Returns the new project id.
  Future<({String id, bool template})?> importBundle() async {
    final String? uri;
    try {
      uri = await _bundles.pick();
    } on Exception catch (e) {
      _say(_message(e));
      return null;
    }
    if (uri == null || !context.mounted) return null;
    final progress = ValueNotifier<double?>(null);
    final close = _showProgress('Importing', progress);
    try {
      final imported = await _bundles.import(uri, onProgress: (v) => progress.value = v);
      if (imported.template) {
        await _repository.saveTemplate(imported.project);
      } else {
        await _repository.save(imported.project);
      }
      close();
      final missing = imported.missing.length;
      _say(
        'Imported “${imported.project.name}”${imported.template ? ' as a template' : ''}'
        '${missing > 0 ? ' ($missing file${missing == 1 ? ' was' : 's were'} not included)' : ''}',
      );
      return (id: imported.project.id, template: imported.template);
    } on Exception catch (e) {
      close();
      _say('Could not import: ${_message(e)}');
      return null;
    } finally {
      unawaited(_bundles.discard(uri));
      progress.dispose();
    }
  }

  Future<void> saveAsTemplate(ProjectSummary p) async {
    final template = await _repository.saveAsTemplate(p.id);
    if (template != null) _say('“${p.name}” saved as a template');
  }

  /// Asks for media for the template's slots and creates a project from it.
  Future<Project?> useTemplate(ProjectSummary t) async {
    final template = await _repository.load(t.id);
    if (template == null || !context.mounted) return null;
    final slots = TemplateSlots.of(template).length;
    final pick = slots == 0
        ? true
        : await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(t.name),
              content: Text(
                'This template has $slots media slot${slots == 1 ? '' : 's'}. Pick up to $slots photos or videos, '
                'in the order they should appear. Slots you leave out keep the template’s media.',
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Pick media')),
              ],
            ),
          );
    if (pick != true || !context.mounted) return null;

    final engine = service<VideoEngine>();
    var assets = const <MediaAsset>[];
    if (slots > 0) {
      final List<String> uris;
      try {
        uris = await engine.pickMedia(MediaPickRequest.visual);
      } on VideoEngineException catch (e) {
        _say(e.message);
        return null;
      }
      if (uris.isEmpty) return null;
      final probed = await Future.wait(
        uris.take(slots).map((uri) async {
          try {
            return (await engine.probe(uri)).toAsset(id: newId('a'), uri: uri);
          } on Exception {
            return null;
          }
        }),
      );
      assets = probed.whereType<MediaAsset>().toList();
      if (assets.length < probed.length) _say('${probed.length - assets.length} file(s) could not be read');
    }
    final count = (await _repository.list()).length;
    return _repository.createFromTemplate(t.id, assets, name: '${t.name} ${count + 1}');
  }

  /// Frees media unpacked from bundles that nothing uses any more.
  Future<void> cleanUp() async {
    try {
      await _bundles.cleanUp(await _repository.referencedUris());
    } on Exception {
      // Best effort: the files are removed on a later delete.
    }
  }

  Future<void> deleteTemplate(ProjectSummary t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete template?'),
        content: Text('“${t.name}” will be removed. Projects made from it are kept.'),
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
      await _repository.deleteTemplate(t.id);
      await cleanUp();
    }
  }

  /// Shows a modal progress dialog; returns a function that closes it.
  VoidCallback _showProgress(String title, ValueNotifier<double?> progress) {
    var open = true;
    final navigator = Navigator.of(context, rootNavigator: true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text(title),
          content: ValueListenableBuilder<double?>(
            valueListenable: progress,
            builder: (context, value, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(value: value),
                const SizedBox(height: 8),
                Text(
                  value == null ? 'Preparing…' : '${(value * 100).round()}%',
                  style: TextStyle(color: Palette.textMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() => open = false);
    return () {
      if (open) navigator.pop();
      open = false;
    };
  }

  static String _message(Exception e) => switch (e) {
    VideoEngineException(:final message) => message,
    ProjectFormatException(:final message) => message,
    FormatException(:final message) => message,
    _ => e.toString(),
  };
}
