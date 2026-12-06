import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:just_video_core/just_video_core.dart';
import 'package:just_video_engine/just_video_engine.dart';
import 'package:material_ui/material_ui.dart' hide Clip;

import '../../app/services.dart';
import '../../app/theme.dart';
import '../../data/app_settings.dart';
import '../../widgets/adaptive_panel.dart';

enum ExportQuality {
  low('Smaller file', 0.06),
  recommended('Recommended', 0.1),
  high('Higher quality', 0.16);

  const ExportQuality(this.label, this.bitsPerPixel);

  final String label;
  final double bitsPerPixel;
}

/// One-tap export settings for common destinations.
enum ExportPreset {
  social('Reels · TikTok · Shorts', 1080, 30, ExportQuality.recommended, ExportCodec.h264),
  youtube('YouTube 1080p', 1080, 30, ExportQuality.high, ExportCodec.h264),
  uhd('4K', 2160, 30, ExportQuality.high, ExportCodec.hevc),
  small('Small (messaging)', 720, 30, ExportQuality.low, ExportCodec.h264),
  gif('GIF', 480, 15, ExportQuality.recommended, ExportCodec.h264, format: ExportFormat.gif);

  const ExportPreset(this.label, this.shortSide, this.fps, this.quality, this.codec, {this.format = ExportFormat.mp4});

  final String label;
  final int shortSide;
  final int fps;
  final ExportQuality quality;
  final ExportCodec codec;
  final ExportFormat format;
}

/// Export options, then progress, then the result.
class ExportSheet extends StatefulWidget {
  const ExportSheet({super.key, required this.project, required this.engine, required this.compile});

  final Project project;
  final VideoEngine engine;

  /// Builds the render plan (drawing text and stickers first).
  final Future<RenderPlan> Function() compile;

  static Future<void> show(BuildContext context, Project project, Future<RenderPlan> Function() compile) =>
      showAdaptivePanel<void>(
        context,
        dismissible: false,
        maxWidth: 600,
        builder: (_) => ExportSheet(project: project, engine: service<VideoEngine>(), compile: compile),
      );

  @override
  State<ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<ExportSheet> {
  final _settings = service<AppSettings>();
  late int _shortSide = _settings.exportShortSide.value;
  late int _fps = _settings.exportFrameRate.value;
  late ExportQuality _quality = ExportQuality.values.firstWhere(
    (q) => q.name == _settings.exportQuality.value,
    orElse: () => ExportQuality.recommended,
  );
  ExportCodec _codec = ExportCodec.h264;
  ExportFormat _format = ExportFormat.mp4;
  ExportPreset? _preset;

  /// Whether the project has HDR video and this device can keep it HDR.
  bool _hdrAvailable = false;
  bool _hdr = false;
  ExportJob? _job;
  ExportStatus? _final;
  String? _savedUri;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.project.assets.values.any((a) => a.isHdr)) {
      widget.engine.hdrExportSupported().then((ok) {
        if (mounted && ok) setState(() => _hdrAvailable = true);
      });
    }
  }

  void _apply(ExportPreset p) => setState(() {
    _preset = p;
    _shortSide = p.shortSide;
    _fps = p.fps;
    _quality = p.quality;
    // Browsers encode H.264 only.
    _codec = kIsWeb ? ExportCodec.h264 : p.codec;
    _format = p.format;
    if (p.format == ExportFormat.gif) _hdr = false;
  });

  /// A manual change leaves the preset (but keeps GIF until changed back).
  void _custom(VoidCallback change) => setState(() {
    change();
    _preset = null;
  });

  static const resolutions = [480, 720, 1080, 1440, 2160];
  static const frameRates = [24, 25, 30, 50, 60];

  (int, int) get _size {
    final s = widget.project.settings;
    final portrait = s.height >= s.width;
    final ratio = portrait ? s.height / s.width : s.width / s.height;
    int even(double v) => math.max(2, (v / 2).round() * 2);
    final long = even(_shortSide * ratio);
    return portrait ? (_shortSide, long) : (long, _shortSide);
  }

  int get _bitrate {
    final (w, h) = _size;
    final codecFactor = (_codec == ExportCodec.hevc || _hdr) ? 0.65 : 1.0;
    return (w * h * _fps * _quality.bitsPerPixel * codecFactor).round().clamp(1000000, 120000000);
  }

  String get _estimate {
    final gifFactor = _format == ExportFormat.gif ? 2.5 : 1.0;
    final bytes = (_bitrate + 192000) / 8 * widget.project.durationUs / usPerSecond * gifFactor;
    return bytes > 1e9 ? '${(bytes / 1e9).toStringAsFixed(2)} GB' : '${(bytes / 1e6).toStringAsFixed(1)} MB';
  }

  Future<void> _start() async {
    _settings.exportShortSide.value = _shortSide;
    _settings.exportFrameRate.value = _fps;
    _settings.exportQuality.value = _quality.name;
    final (w, h) = _size;
    final name = '${widget.project.name}_${DateTime.now().millisecondsSinceEpoch ~/ 1000}'.replaceAll(
      RegExp(r'[^A-Za-z0-9_ -]'),
      '_',
    );
    try {
      final job = await widget.engine.export(
        await widget.compile(),
        ExportSettings(
          width: w,
          height: h,
          frameRate: _fps.toDouble(),
          videoBitrate: _bitrate,
          codec: _hdr ? ExportCodec.hevc : _codec,
          fileName: name,
          hdr: _hdr,
          format: _format,
        ),
      );
      setState(() => _job = job);
      final result = await job.done;
      if (!mounted) return;
      setState(() => _final = result);
      if (result.state == ExportState.completed && result.path != null) {
        final uri = await widget.engine.saveToGallery(result.path!, displayName: name);
        if (mounted) setState(() => _savedUri = uri);
      }
    } on VideoEngineException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 200),
          child: _job == null && _error == null ? _options(context) : _progress(context),
        ),
      ),
    );
  }

  Widget _options(BuildContext context) {
    final (w, h) = _size;
    final canExport = widget.engine.canExport && !widget.project.isEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.file_upload_outlined, color: Palette.accentText),
            const SizedBox(width: 10),
            Expanded(child: Text('Export', style: Theme.of(context).textTheme.titleLarge)),
            IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
          ],
        ),
        const SizedBox(height: 8),
        _label('Presets'),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final p in ExportPreset.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(label: Text(p.label), selected: _preset == p, onSelected: (_) => _apply(p)),
                ),
            ],
          ),
        ),
        _label('Format'),
        SegmentedButton<ExportFormat>(
          segments: const [
            ButtonSegment(value: ExportFormat.mp4, label: Text('Video (MP4)')),
            ButtonSegment(value: ExportFormat.gif, label: Text('GIF')),
          ],
          selected: {_format},
          showSelectedIcon: false,
          onSelectionChanged: (s) => _custom(() {
            _format = s.first;
            if (_format == ExportFormat.gif) {
              _shortSide = math.min(_shortSide, 480);
              _fps = math.min(_fps, 15);
              _hdr = false;
            }
          }),
        ),
        _label('Resolution'),
        Wrap(
          spacing: 8,
          children: [
            for (final r in resolutions)
              ChoiceChip(
                label: Text(
                  r == 2160
                      ? '4K'
                      : r == 1440
                      ? '2K'
                      : '${r}p',
                ),
                selected: r == _shortSide,
                onSelected: (_) => _custom(() => _shortSide = r),
              ),
          ],
        ),
        _label('Frame rate'),
        Wrap(
          spacing: 8,
          children: [
            for (final f in frameRates)
              ChoiceChip(label: Text('$f'), selected: f == _fps, onSelected: (_) => _custom(() => _fps = f)),
          ],
        ),
        _label('Quality'),
        SegmentedButton<ExportQuality>(
          segments: [for (final q in ExportQuality.values) ButtonSegment(value: q, label: Text(q.label))],
          selected: {_quality},
          showSelectedIcon: false,
          onSelectionChanged: (s) => _custom(() => _quality = s.first),
        ),
        if (!kIsWeb) _label('Codec'),
        if (!kIsWeb)
          SegmentedButton<ExportCodec>(
            segments: const [
              ButtonSegment(value: ExportCodec.h264, label: Text('H.264')),
              ButtonSegment(value: ExportCodec.hevc, label: Text('HEVC (smaller)')),
            ],
            selected: {_codec},
            showSelectedIcon: false,
            onSelectionChanged: _hdr || _format == ExportFormat.gif ? null : (s) => _custom(() => _codec = s.first),
          ),
        if (_hdrAvailable && _format == ExportFormat.mp4)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('HDR (10-bit)'),
            subtitle: const Text('Keeps HDR colour and brightness; plays best on HDR screens.'),
            value: _hdr,
            onChanged: (v) => setState(() => _hdr = v),
          ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: Palette.surfaceHigh,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Palette.outline),
          ),
          child: Row(
            children: [
              Icon(Icons.info_outline, size: 18, color: Palette.textMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '$w × $h · $_fps fps · ${(_bitrate / 1e6).toStringAsFixed(1)} Mbps',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontFeatures: tabularFigures),
                ),
              ),
              Text('about $_estimate', style: Theme.of(context).textTheme.titleSmall),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: canExport ? _start : null,
            icon: const Icon(Icons.file_upload_outlined),
            label: Text(widget.engine.canExport ? 'Export video' : 'Export is not available on this platform yet'),
          ),
        ),
      ],
    );
  }

  Widget _progress(BuildContext context) {
    final job = _job;
    final done = _final;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        if (_error != null) ...[
          Icon(Icons.error_outline, color: Palette.danger, size: 40),
          const SizedBox(height: 12),
          Text(_error!, textAlign: TextAlign.center),
        ] else if (done == null && job != null)
          ValueListenableBuilder<ExportStatus>(
            valueListenable: job.status,
            builder: (context, s, _) => Column(
              children: [
                Text(
                  'Exporting… ${(s.progress * 100).round()}%',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontFeatures: tabularFigures),
                ),
                const SizedBox(height: 16),
                LinearProgressIndicator(
                  value: s.progress == 0 ? null : s.progress,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                ),
                const SizedBox(height: 8),
                Text('Keep the app open until export finishes.', style: TextStyle(color: Palette.textMuted)),
              ],
            ),
          )
        else if (done != null) ...[
          Icon(
            done.state == ExportState.completed ? Icons.check_circle : Icons.error_outline,
            color: done.state == ExportState.completed ? Palette.success : Palette.danger,
            size: 44,
          ),
          const SizedBox(height: 12),
          Text(
            switch (done.state) {
              ExportState.completed when kIsWeb => _savedUri != null ? 'Downloaded' : 'Downloading…',
              ExportState.completed => _savedUri != null ? 'Saved to your gallery' : 'Saving to gallery…',
              ExportState.cancelled => 'Export cancelled',
              _ => 'Export failed: ${done.error ?? 'unknown error'}',
            },
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (done.state == ExportState.completed)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${(done.sizeBytes / 1e6).toStringAsFixed(1)} MB in ${(done.elapsedMs / 1000).toStringAsFixed(1)} s',
                textAlign: TextAlign.center,
                style: TextStyle(color: Palette.textMuted),
              ),
            ),
        ],
        const SizedBox(height: 20),
        if (done == null && _error == null && job != null)
          OutlinedButton(onPressed: job.cancel, child: const Text('Cancel'))
        else
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
      ],
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 6),
    child: Text(text, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Palette.textMuted)),
  );
}
