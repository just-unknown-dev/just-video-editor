import 'package:flutter/services.dart';
import 'package:just_video_engine/just_video_engine.dart' hide Clip;
import 'package:material_ui/material_ui.dart';

import '../../ai/device_check.dart';
import '../../ai/model_catalog.dart';
import '../../ai/model_store.dart';
import '../../app/services.dart';
import '../../app/theme.dart';
import '../../widgets/beta_tag.dart';

/// Downloads open video models and the runtime that runs them, after a
/// check of what this device can handle.
class AiModelsPage extends StatefulWidget {
  const AiModelsPage({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AiModelsPage()));

  @override
  State<AiModelsPage> createState() => _AiModelsPageState();
}

class _AiModelsPageState extends State<AiModelsPage> {
  final _store = service<ModelStore>();
  late Future<GenerationSupport> _support = _store.support();

  @override
  void initState() {
    super.initState();
    _store.revision.addListener(_changed);
    _store.downloads.addListener(_rebuild);
    _store.accepted.addListener(_rebuild);
    _store.hasToken.addListener(_rebuild);
    _store.preferredRuntime.addListener(_changed);
  }

  @override
  void dispose() {
    _store.revision.removeListener(_changed);
    _store.downloads.removeListener(_rebuild);
    _store.accepted.removeListener(_rebuild);
    _store.hasToken.removeListener(_rebuild);
    _store.preferredRuntime.removeListener(_changed);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  /// Files changed: the free space and (after a runtime install) the
  /// graphics check change too.
  void _changed() {
    if (!mounted) return;
    // A block body: an arrow would return the Future, which setState rejects.
    final support = _store.support(refresh: true);
    setState(() {
      _support = support;
    });
  }

  Future<void> _download(VideoModel model, ModelFit? fit) async {
    if (!_store.accepted.value.contains(model.id)) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => _LicenseDialog(model: model, fit: fit, bytes: _store.missingBytes(model.files)),
      );
      if (ok != true) return;
      _store.accept(model);
    }
    _store.downloadModel(model);
  }

  Future<void> _delete(String name, Future<void> Function() delete) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete $name?'),
        content: const Text('Its files are removed from this device. Videos you made with it stay.'),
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
    if (ok == true) await delete();
  }

  Future<void> _editToken() async {
    final current = await _store.token();
    if (!mounted) return;
    final token = await showDialog<String>(
      context: context,
      builder: (_) => _TokenDialog(initial: current ?? ''),
    );
    if (token != null) await _store.setToken(token);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: Palette.background,
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            Flexible(child: Text('AI video models', overflow: TextOverflow.ellipsis)),
            BetaTag(),
          ],
        ),
      ),
      body: FutureBuilder<GenerationSupport>(
        future: _support,
        builder: (context, snapshot) {
          final support = snapshot.data;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  Text(
                    'Generate video on this device with open models. Nothing is uploaded: the models run here, '
                    'once downloaded.',
                    style: TextStyle(color: Palette.textMuted),
                  ),
                  const SizedBox(height: 12),
                  if (!_store.supported)
                    const _Notice(
                      icon: Icons.desktop_windows_outlined,
                      text: 'Video generation needs the Windows, macOS, Linux or Android app.',
                    )
                  else ...[
                    if (_store.runtimes.isEmpty)
                      const _Notice(
                        icon: Icons.phone_android,
                        text:
                            'Generating video on phones is coming in a later update. You can check this device '
                            'and download models now.',
                      ),
                    _DeviceCard(support: support, loading: snapshot.connectionState != ConnectionState.done),
                    if (_store.runtimes.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Text('Generation runtime', style: text.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        'The engine that runs the models (stable-diffusion.cpp).'
                        '${_store.activeRuntime == null ? ' Download one first.' : ''}',
                        style: TextStyle(fontSize: 13, color: Palette.textMuted),
                      ),
                      const SizedBox(height: 8),
                      for (final r in _store.runtimes)
                        if (support == null || _store.isRuntimeReady(r) || runtimeSuits(r, support)) _runtimeTile(r),
                    ],
                    const SizedBox(height: 20),
                    Text('Models', style: text.titleMedium),
                    const SizedBox(height: 8),
                    for (final m in ModelCatalog.models)
                      _ModelCard(
                        model: m,
                        store: _store,
                        fit: support == null ? null : checkModel(m, support),
                        onDownload: _download,
                        onDelete: () => _delete(m.name, () => _store.deleteModel(m)),
                      ),
                    const SizedBox(height: 20),
                    Text('Hugging Face', style: text.titleMedium),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.key_outlined),
                      title: Text(_store.hasToken.value ? 'Access token saved' : 'Access token (optional)'),
                      subtitle: Text(
                        'Only needed for models that ask you to sign in and accept their terms on Hugging Face. '
                        'The models above do not. Kept encrypted on this device and sent to huggingface.co alone.',
                        style: TextStyle(fontSize: 12, color: Palette.textMuted),
                      ),
                      trailing: TextButton(
                        onPressed: _editToken,
                        child: Text(_store.hasToken.value ? 'Change' : 'Add'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _runtimeTile(GenerationRuntime r) {
    final ready = _store.isRuntimeReady(r);
    final state = _store.downloads.value[r.id];
    final active = _store.activeRuntime?.id == r.id;
    final several = _store.runtimes.where(_store.isRuntimeReady).length > 1;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: Palette.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(
                        '${r.description} ${formatBytes(r.bytes)}.',
                        style: TextStyle(fontSize: 12, color: Palette.textMuted),
                      ),
                    ],
                  ),
                ),
                if (ready) ...[
                  if (several)
                    active
                        ? Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text('In use', style: TextStyle(color: Palette.success)),
                          )
                        : TextButton(
                            onPressed: () => _store.preferredRuntime.value = r.id,
                            child: const Text('Use this'),
                          )
                  else
                    Icon(Icons.check_circle, color: Palette.success),
                  IconButton(
                    tooltip: 'Delete',
                    onPressed: () => _delete(r.name, () => _store.deleteRuntime(r)),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ] else if (state == null || state.stage == DownloadStage.failed)
                  FilledButton.tonal(
                    onPressed: () => _store.downloadRuntime(r),
                    child: Text(state == null ? 'Download' : 'Retry'),
                  ),
              ],
            ),
            if (state != null) _DownloadProgress(id: r.id, state: state, store: _store),
            if (ready && several && active && _store.preferredRuntime.value != null)
              Text(
                'Switching runtime takes effect after restarting the app.',
                style: TextStyle(fontSize: 12, color: Palette.textMuted),
              ),
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Palette.accentSoft, borderRadius: BorderRadius.circular(8)),
      child: Row(
        children: [
          Icon(icon, color: Palette.accentText),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

/// What this device has: graphics, memory, free space.
class _DeviceCard extends StatelessWidget {
  const _DeviceCard({required this.support, required this.loading});

  final GenerationSupport? support;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final s = support;
    final gpu = s?.bestGpu;
    final others = [
      for (final d in s?.devices ?? const <GenerationDevice>[])
        if (d.isGpu && d.name != gpu?.name) d,
    ];
    Widget row(IconData icon, String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: Palette.textMuted),
          const SizedBox(width: 10),
          SizedBox(width: 110, child: Text(label, style: TextStyle(color: Palette.textMuted))),
          Expanded(child: Text(value)),
        ],
      ),
    );
    return Card(
      margin: EdgeInsets.zero,
      color: Palette.surface,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('This device', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (s == null && loading)
              const LinearProgressIndicator()
            else ...[
              row(
                Icons.memory,
                'Graphics',
                s == null || !s.runtimeLoaded
                    ? (s?.reason ?? 'Not checked')
                    : gpu == null
                    ? 'None found that can run models'
                    : '${gpu.description} · ${formatBytes(gpu.totalBytes)} '
                          '(${gpu.backend}${gpu.kind == GenerationDeviceKind.integratedGpu ? ', built in' : ''})',
              ),
              for (final d in others)
                row(Icons.memory, '', '${d.description} · ${formatBytes(d.totalBytes)}'),
              row(
                Icons.developer_board,
                'Memory',
                (s?.ramBytes ?? 0) > 0 ? '${formatBytes(s!.ramBytes)} (${formatBytes(s.freeRamBytes)} free)' : 'Unknown',
              ),
              row(
                Icons.storage,
                'Free space',
                s?.freeDiskBytes == null ? 'Unknown' : formatBytes(s!.freeDiskBytes!),
              ),
              if (s?.runtimeVersion case final v? when v.isNotEmpty) row(Icons.info_outline, 'Runtime', v),
            ],
          ],
        ),
      ),
    );
  }
}

class _ModelCard extends StatelessWidget {
  const _ModelCard({
    required this.model,
    required this.store,
    required this.fit,
    required this.onDownload,
    required this.onDelete,
  });

  final VideoModel model;
  final ModelStore store;
  final ModelFit? fit;
  final Future<void> Function(VideoModel, ModelFit?) onDownload;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final ready = store.isModelReady(model);
    final state = store.downloads.value[model.id];
    final missing = store.missingBytes(model.files);
    final f = fit;
    final fitColor = switch (f?.fit) {
      Fit.good => Palette.success,
      Fit.slow => Palette.warning,
      Fit.no => Palette.danger,
      Fit.unknown || null => Palette.textMuted,
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: Palette.surface,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(model.name, style: Theme.of(context).textTheme.titleMedium),
                          Text('by ${model.maker}', style: TextStyle(fontSize: 12, color: Palette.textMuted)),
                          if (model.experimental) _Tag('Experimental', Palette.warning),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(model.summary),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (ready)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_circle, color: Palette.success),
                      IconButton(tooltip: 'Delete', onPressed: onDelete, icon: const Icon(Icons.delete_outline)),
                    ],
                  )
                else if (state == null || state.stage == DownloadStage.failed)
                  FilledButton(
                    onPressed: () => onDownload(model, f),
                    child: Text(state == null ? 'Download ${formatBytes(missing)}' : 'Retry'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final m in model.modes) _Tag(m.label, Palette.accentText),
                if (model.makesSound) _Tag('With sound', Palette.accentText),
                _Tag('${formatBytes(model.bytes)} in all', Palette.textMuted),
              ],
            ),
            if (f != null) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    switch (f.fit) {
                      Fit.good => Icons.check_circle_outline,
                      Fit.slow => Icons.hourglass_bottom,
                      Fit.no => Icons.block,
                      Fit.unknown => Icons.help_outline,
                    },
                    size: 18,
                    color: fitColor,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${f.fit.label}. ',
                            style: TextStyle(color: fitColor, fontWeight: FontWeight.w600),
                          ),
                          TextSpan(text: f.reason),
                        ],
                      ),
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ],
            if (model.note case final note?) ...[
              const SizedBox(height: 6),
              Text(note, style: TextStyle(fontSize: 12, color: Palette.textMuted)),
            ],
            const SizedBox(height: 6),
            Text(
              'License: ${model.licenses.map((l) => l.name).join(', ')}',
              style: TextStyle(fontSize: 12, color: Palette.textMuted),
            ),
            if (state != null) _DownloadProgress(id: model.id, state: state, store: store),
          ],
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.label, this.color);

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: color.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(label, style: TextStyle(fontSize: 11, color: color)),
    );
  }
}

class _DownloadProgress extends StatelessWidget {
  const _DownloadProgress({required this.id, required this.state, required this.store});

  final String id;
  final DownloadState state;
  final ModelStore store;

  @override
  Widget build(BuildContext context) {
    if (state.stage == DownloadStage.failed) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          children: [
            Icon(Icons.error_outline, size: 18, color: Palette.danger),
            const SizedBox(width: 8),
            Expanded(child: Text(state.error ?? 'Download failed', style: TextStyle(color: Palette.danger))),
            TextButton(onPressed: () => store.dismiss(id), child: const Text('Dismiss')),
          ],
        ),
      );
    }
    final label = switch (state.stage) {
      DownloadStage.waiting => 'Waiting for the download before it',
      DownloadStage.downloading => '${formatBytes(state.done)} of ${formatBytes(state.total)}',
      DownloadStage.verifying => 'Checking the download',
      DownloadStage.unpacking => 'Unpacking',
      DownloadStage.failed => '',
    };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(
                  value: state.stage == DownloadStage.downloading && state.total > 0 ? state.fraction : null,
                ),
                const SizedBox(height: 4),
                Text(label, style: TextStyle(fontSize: 12, color: Palette.textMuted)),
              ],
            ),
          ),
          TextButton(onPressed: () => store.cancel(id), child: const Text('Cancel')),
        ],
      ),
    );
  }
}

class _LicenseDialog extends StatefulWidget {
  const _LicenseDialog({required this.model, required this.fit, required this.bytes});

  final VideoModel model;
  final ModelFit? fit;

  /// Still to download (files shared with installed models are there).
  final int bytes;

  @override
  State<_LicenseDialog> createState() => _LicenseDialogState();
}

class _LicenseDialogState extends State<_LicenseDialog> {
  bool _accepted = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.model;
    return AlertDialog(
      title: Text('Licenses of ${m.name}'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'These open models come from their makers under their own licenses. Read them before downloading; '
                'the summaries are a guide, the full text applies.',
                style: TextStyle(fontSize: 13, color: Palette.textMuted),
              ),
              for (final l in m.licenses) ...[
                const SizedBox(height: 12),
                Text(l.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(l.summary, style: const TextStyle(fontSize: 13)),
                Row(
                  children: [
                    Expanded(
                      child: SelectableText(l.url, style: TextStyle(fontSize: 12, color: Palette.accentText)),
                    ),
                    IconButton(
                      tooltip: 'Copy link',
                      iconSize: 18,
                      onPressed: () => Clipboard.setData(ClipboardData(text: l.url)),
                      icon: const Icon(Icons.copy),
                    ),
                  ],
                ),
              ],
              if (widget.fit case final f? when f.fit != Fit.good) ...[
                const SizedBox(height: 12),
                Text(
                  '${f.fit.label}: ${f.reason}',
                  style: TextStyle(
                    fontSize: 13,
                    color: switch (f.fit) {
                      Fit.no => Palette.danger,
                      Fit.slow => Palette.warning,
                      Fit.good || Fit.unknown => Palette.textMuted,
                    },
                  ),
                ),
              ],
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _accepted,
                onChanged: (v) => setState(() => _accepted = v ?? false),
                title: const Text('I have read and accept these licenses'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(
          onPressed: _accepted ? () => Navigator.pop(context, true) : null,
          child: Text('Download ${formatBytes(widget.bytes)}'),
        ),
      ],
    );
  }
}

class _TokenDialog extends StatefulWidget {
  const _TokenDialog({required this.initial});

  final String initial;

  @override
  State<_TokenDialog> createState() => _TokenDialogState();
}

class _TokenDialogState extends State<_TokenDialog> {
  late final _text = TextEditingController(text: widget.initial);
  bool _show = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Hugging Face access token'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Create a read-only token at huggingface.co/settings/tokens. It is stored encrypted on this device.',
              style: TextStyle(fontSize: 13, color: Palette.textMuted),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _text,
              obscureText: !_show,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                hintText: 'hf_…',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _show = !_show),
                  icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.initial.isNotEmpty)
          TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('Remove')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, _text.text.trim()), child: const Text('Save')),
      ],
    );
  }
}
