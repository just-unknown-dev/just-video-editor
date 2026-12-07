import 'dart:async';

import 'package:just_signals/just_signals.dart';
import 'package:just_video_engine/just_video_engine.dart' hide Clip;
import 'package:material_ui/material_ui.dart';

import '../../../ai/device_check.dart';
import '../../../ai/model_catalog.dart';
import '../../../ai/model_store.dart';
import '../../../app/services.dart';
import '../../../app/theme.dart';
import '../../../widgets/host_sheet.dart';
import '../../ai/ai_models_page.dart';
import '../editor_controller.dart';
import '../generation_tools.dart';
import 'clip_panels.dart';

/// Generates a clip from a prompt (and a picture or clip to start from)
/// with a downloaded open model.
class GenerateVideoPanel extends StatefulWidget {
  const GenerateVideoPanel({super.key, required this.controller});

  final EditorController controller;

  @override
  State<GenerateVideoPanel> createState() => _GenerateVideoPanelState();
}

class _GenerateVideoPanelState extends State<GenerateVideoPanel> {
  final _store = service<ModelStore>();
  final _prompt = TextEditingController();
  late final Future<GenerationSupport> _support = _store.support();

  VideoMode _mode = VideoMode.text;
  VideoModel? _model;
  VideoQuality _quality = VideoQuality.standard;
  late VideoShape _shape = _shapeOfProject();
  double _seconds = 2;
  bool _fullDecoder = false;

  /// A picture chosen from files for [VideoMode.picture] (instead of the
  /// selected clip).
  String? _picture;

  EditorController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _store.revision.addListener(_rebuild);
    _prompt.addListener(_rebuild);
  }

  @override
  void dispose() {
    _store.revision.removeListener(_rebuild);
    _prompt.dispose();
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  VideoShape _shapeOfProject() {
    final s = c.current.settings;
    if (s.width == s.height) return VideoShape.square;
    return s.width > s.height ? VideoShape.landscape : VideoShape.portrait;
  }

  Future<void> _openModels() async {
    final nav = Navigator.of(context);
    closeHostSheet(context);
    await nav.push(MaterialPageRoute<void>(builder: (_) => const AiModelsPage()));
  }

  Future<void> _choosePicture() async {
    final uris = await c.engine.pickMedia(
      const MediaPickRequest(video: false, image: true, audio: false, multiple: false),
    );
    if (uris.isNotEmpty && mounted) setState(() => _picture = uris.first);
  }

  @override
  Widget build(BuildContext context) {
    return PanelSection(
      title: 'Generate video',
      // The start picture follows the selection.
      child: SignalConsumer(signals: [c.project, c.selection, c.aiTask], builder: (context, _) => _body(context)),
    );
  }

  Widget _body(BuildContext context) {
    final muted = TextStyle(fontSize: 13, color: Palette.textMuted);
    if (!_store.supported || _store.runtimes.isEmpty) {
      return _Empty(
        text: _store.supported
            ? 'Generating video on phones is coming in a later update. You can check this device and download '
                  'models already.'
            : 'Video generation needs the Windows, macOS, Linux or Android app.',
        action: _store.supported ? 'AI video models' : null,
        onAction: _openModels,
      );
    }
    final ready = _store.readyModels;
    if (_store.activeRuntime == null || ready.isEmpty) {
      return _Empty(
        text: _store.activeRuntime == null
            ? 'Download the generation runtime and a model to make videos on this computer, from a description or '
                  'a picture. They run here; nothing is uploaded.'
            : 'Download a model to make videos on this computer.',
        action: 'Get models',
        onAction: _openModels,
      );
    }

    final modes = {for (final m in ready) ...m.modes};
    final mode = modes.contains(_mode) ? _mode : VideoMode.text;
    final usable = ready.where((m) => m.modes.contains(mode)).toList();
    final model = usable.contains(_model) ? _model! : usable.first;
    final quality = model.qualities.contains(_quality) ? _quality : model.qualities.last;
    final (w, h) = model.sizes[quality]![_shape]!;
    final seconds = _seconds.clamp(1, model.maxSeconds).toDouble();
    final frames = model.framesFor(seconds);
    final selected = c.selectedClip;
    final selectedAsset = selected == null ? null : c.assetOf(selected);
    final visualSelected = selectedAsset?.kind.isVisual ?? false;
    final cuda = _store.activeRuntime?.nvidiaOnly ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (modes.length > 1) ...[
          SegmentedButton<VideoMode>(
            showSelectedIcon: false,
            segments: [
              for (final m in VideoMode.values)
                if (modes.contains(m)) ButtonSegment(value: m, label: Text(m.label)),
            ],
            selected: {mode},
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
          const SizedBox(height: 10),
        ],
        if (mode == VideoMode.picture) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  _picture != null
                      ? 'Starts from ${Uri.parse(_picture!).pathSegments.last}'
                      : visualSelected
                      ? 'Starts from the selected clip at the playhead'
                      : 'Choose a picture, or select a clip',
                  style: muted,
                ),
              ),
              if (_picture != null)
                IconButton(
                  tooltip: 'Use the selected clip instead',
                  onPressed: () => setState(() => _picture = null),
                  icon: const Icon(Icons.close, size: 18),
                ),
              TextButton.icon(
                onPressed: _choosePicture,
                icon: const Icon(Icons.image_outlined, size: 18),
                label: const Text('Choose…'),
              ),
            ],
          ),
          const SizedBox(height: 6),
        ],
        if (mode == VideoMode.extend) ...[
          Text(
            visualSelected
                ? 'Continues the selected clip from its last frame; the new clip goes right after it.'
                : 'Select the clip to continue.',
            style: muted,
          ),
          const SizedBox(height: 10),
        ],
        TextField(
          controller: _prompt,
          minLines: 3,
          maxLines: 6,
          decoration: InputDecoration(
            hintText: mode == VideoMode.text
                ? 'Describe the scene, the subject and how things move…'
                : 'Describe what happens next…',
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        if (usable.length > 1) ...[
          DropdownButtonFormField<VideoModel>(
            initialValue: model,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Model', border: OutlineInputBorder()),
            items: [for (final m in usable) DropdownMenuItem(value: m, child: Text(m.name))],
            onChanged: (m) => setState(() => _model = m),
          ),
          const SizedBox(height: 12),
        ] else
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('Model: ${model.name}', style: muted),
          ),
        SegmentedButton<VideoShape>(
          showSelectedIcon: false,
          // Icons: the panel can be narrow, and the size line below says the rest.
          segments: [
            for (final s in VideoShape.values)
              ButtonSegment(
                value: s,
                tooltip: s.label,
                icon: Icon(switch (s) {
                  VideoShape.landscape => Icons.crop_landscape,
                  VideoShape.portrait => Icons.crop_portrait,
                  VideoShape.square => Icons.crop_square,
                }),
              ),
          ],
          selected: {_shape},
          onSelectionChanged: (s) => setState(() => _shape = s.first),
        ),
        const SizedBox(height: 8),
        if (model.qualities.length > 1)
          SegmentedButton<VideoQuality>(
            showSelectedIcon: false,
            segments: [
              for (final q in VideoQuality.values)
                if (model.qualities.contains(q)) ButtonSegment(value: q, label: Text(q.label)),
            ],
            selected: {quality},
            onSelectionChanged: (s) => setState(() => _quality = s.first),
          ),
        Row(
          children: [
            const SizedBox(width: 64, child: Text('Length', style: TextStyle(fontSize: 13))),
            Expanded(
              child: Slider(
                value: seconds,
                min: 1,
                max: model.maxSeconds.toDouble(),
                divisions: model.maxSeconds - 1,
                onChanged: (v) => setState(() => _seconds = v),
              ),
            ),
            SizedBox(width: 40, child: Text('${seconds.round()} s', textAlign: TextAlign.right)),
          ],
        ),
        if (cuda && model.tinyVae != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Finest detail'),
            subtitle: Text('Full decoder: sharper, takes longer', style: muted),
            value: _fullDecoder,
            onChanged: (v) => setState(() => _fullDecoder = v),
          ),
        FutureBuilder<GenerationSupport>(
          future: _support,
          builder: (context, snapshot) {
            final fit = snapshot.data == null ? null : checkModel(model, snapshot.data!);
            return Text(
              [
                '$w×$h · $frames frames at ${model.fps} fps',
                if (model.makesSound) 'with sound',
                if (fit != null && fit.fit != Fit.good) fit.fit.label.toLowerCase(),
              ].join(' · '),
              style: muted,
            );
          },
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            // One AI task at a time (the banner above the editor shows it).
            onPressed: _prompt.text.trim().isEmpty || c.aiTask.value != null
                ? null
                : () {
                    final prompt = _prompt.text;
                    final picture = mode == VideoMode.picture ? _picture : null;
                    closeHostSheet(context);
                    unawaited(
                      c.generateVideo(
                        model: model,
                        mode: mode,
                        prompt: prompt,
                        quality: quality,
                        shape: _shape,
                        seconds: seconds,
                        pictureUri: picture,
                        fullDecoder: _fullDecoder && cuda,
                      ),
                    );
                  },
            icon: const Icon(Icons.movie_creation_outlined),
            label: Text(c.aiTask.value?.label == 'Generating video' ? 'Generating…' : 'Generate'),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(onPressed: _openModels, child: const Text('Manage models')),
        ),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.text, required this.action, required this.onAction});

  final String text;
  final String? action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: TextStyle(color: Palette.textMuted)),
          if (action case final a?) ...[
            const SizedBox(height: 12),
            FilledButton.icon(onPressed: onAction, icon: const Icon(Icons.download_outlined), label: Text(a)),
          ],
        ],
      ),
    );
  }
}
