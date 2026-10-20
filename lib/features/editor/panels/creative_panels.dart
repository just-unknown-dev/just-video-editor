import 'dart:async';

import 'package:flutter/material.dart' hide Clip;
import 'package:just_colours/just_colours.dart';
import 'package:just_signals/just_signals.dart';
import 'package:just_video_core/just_video_core.dart';

import '../../../app/services.dart';
import '../../../app/theme.dart';
import '../../../media/sound_library.dart';
import '../editor_controller.dart';
import 'clip_panels.dart';
import '../../../widgets/host_sheet.dart';

// -----------------------------------------------------------------------------
// Text
// -----------------------------------------------------------------------------

/// Editor for the selected text clip: content, look and animations.
class TextPanel extends StatefulWidget {
  const TextPanel({super.key, required this.controller});

  final EditorController controller;

  @override
  State<TextPanel> createState() => _TextPanelState();
}

class _TextPanelState extends State<TextPanel> {
  late final TextEditingController _text = TextEditingController(
    text: widget.controller.selectedClip?.text?.text ?? '',
  );

  static const fonts = {
    'Sans': 'sans-serif',
    'Condensed': 'sans-serif-condensed',
    'Serif': 'serif',
    'Mono': 'monospace',
    'Script': 'cursive',
    'Casual': 'casual',
    'Small caps': 'sans-serif-smallcaps',
  };

  static const swatches = [0xFFFFFFFF, 0xFF000000, 0xFFFFD54F, 0xFFFF5A6A, 0xFF7C5CFF, 0xFF22D3EE, 0xFF39FF14];

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return SelectedClipBuilder(
      controller: c,
      builder: (context, clip, _) {
        final t = clip.text;
        if (t == null) {
          return const PanelSection(
            title: 'Text',
            child: Text('Select a text clip', style: TextStyle(color: Palette.textMuted)),
          );
        }
        void set(TextContent next) => c.updateText(next);

        Widget colorRow(String label, int value, ValueChanged<int> onPick, {bool allowNone = false}) => Row(
          children: [
            SizedBox(width: 84, child: Text(label, style: const TextStyle(fontSize: 13))),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    if (allowNone)
                      _Dot(
                        color: const Color(0x00000000),
                        selected: (value >> 24) == 0,
                        onTap: () => onPick(0x00000000),
                        none: true,
                      ),
                    for (final sw in swatches) _Dot(color: Color(sw), selected: value == sw, onTap: () => onPick(sw)),
                    IconButton(
                      tooltip: 'Custom colour',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.palette_outlined, size: 20),
                      onPressed: () async {
                        final picked = await ColourQuickPickerDialog.show(
                          context,
                          initialColor: Color(value),
                          title: label,
                        );
                        if (picked != null) onPick(picked.toARGB32());
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PanelSection(
              title: 'Text',
              child: TextField(
                controller: _text,
                minLines: 1,
                maxLines: 4,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  isDense: true,
                  hintText: 'Type something',
                ),
                onChanged: (v) => set(t.copyWith(text: v)),
                onEditingComplete: c.sealHistory,
              ),
            ),
            PanelSection(
              title: 'Style',
              child: SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final entry in TextContent.presets.entries)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          label: Text(entry.key),
                          onPressed: () {
                            set(
                              entry.value.copyWith(
                                text: t.text,
                                animationIn: t.animationIn,
                                animationOut: t.animationOut,
                              ),
                            );
                            c.sealHistory();
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
            PanelSection(
              title: 'Font',
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final f in fonts.entries)
                    ChoiceChip(
                      label: Text(f.key, style: TextStyle(fontFamily: f.value)),
                      selected: t.fontFamily == f.value,
                      onSelected: (_) => set(t.copyWith(fontFamily: f.value)),
                    ),
                  FilterChip(
                    label: const Text('Bold'),
                    selected: t.bold,
                    onSelected: (v) => set(t.copyWith(bold: v)),
                  ),
                  FilterChip(
                    label: const Text('Italic'),
                    selected: t.italic,
                    onSelected: (v) => set(t.copyWith(italic: v)),
                  ),
                ],
              ),
            ),
            PanelSection(
              title: 'Look',
              child: Column(
                children: [
                  ValueSlider(
                    label: 'Size',
                    value: t.fontSize * 1000,
                    min: 15,
                    max: 200,
                    defaultValue: 60,
                    controller: c,
                    format: (v) => v.round().toString(),
                    onChanged: (v) => set(t.copyWith(fontSize: v / 1000)),
                  ),
                  colorRow('Colour', t.color, (v) => set(t.copyWith(color: v))),
                  ValueSlider(
                    label: 'Outline',
                    value: t.strokeWidth * 100,
                    min: 0,
                    max: 30,
                    defaultValue: 0,
                    controller: c,
                    format: (v) => v.round().toString(),
                    onChanged: (v) => set(t.copyWith(strokeWidth: v / 100)),
                  ),
                  if (t.strokeWidth > 0) colorRow('Outline', t.strokeColor, (v) => set(t.copyWith(strokeColor: v))),
                  colorRow('Box', t.backgroundColor, (v) => set(t.copyWith(backgroundColor: v)), allowNone: true),
                  Row(
                    children: [
                      SegmentedButton<TextAlignment>(
                        segments: const [
                          ButtonSegment(value: TextAlignment.left, icon: Icon(Icons.format_align_left)),
                          ButtonSegment(value: TextAlignment.center, icon: Icon(Icons.format_align_center)),
                          ButtonSegment(value: TextAlignment.right, icon: Icon(Icons.format_align_right)),
                        ],
                        selected: {t.align},
                        showSelectedIcon: false,
                        onSelectionChanged: (s) => set(t.copyWith(align: s.first)),
                      ),
                      const Spacer(),
                      FilterChip(
                        label: const Text('Shadow'),
                        selected: t.shadow,
                        onSelected: (v) => set(t.copyWith(shadow: v)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            PanelSection(
              title: 'Animation',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('In', style: TextStyle(fontSize: 12, color: Palette.textMuted)),
                  _AnimationChips(
                    selected: t.animationIn,
                    onSelected: (a) => set(t.copyWith(animationIn: a)),
                  ),
                  const SizedBox(height: 6),
                  const Text('Out', style: TextStyle(fontSize: 12, color: Palette.textMuted)),
                  _AnimationChips(
                    selected: t.animationOut,
                    exclude: const {TextAnimation.typewriter},
                    onSelected: (a) => set(t.copyWith(animationOut: a)),
                  ),
                  ValueSlider(
                    label: 'In time',
                    value: t.animationInUs / usPerSecond,
                    min: 0.1,
                    max: 3,
                    defaultValue: 0.4,
                    controller: c,
                    format: (v) => '${v.toStringAsFixed(1)}s',
                    onChanged: (v) => set(t.copyWith(animationInUs: (v * usPerSecond).round())),
                  ),
                  ValueSlider(
                    label: 'Out time',
                    value: t.animationOutUs / usPerSecond,
                    min: 0.1,
                    max: 3,
                    defaultValue: 0.3,
                    controller: c,
                    format: (v) => '${v.toStringAsFixed(1)}s',
                    onChanged: (v) => set(t.copyWith(animationOutUs: (v * usPerSecond).round())),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _AnimationChips extends StatelessWidget {
  const _AnimationChips({required this.selected, required this.onSelected, this.exclude = const {}});

  final TextAnimation selected;
  final ValueChanged<TextAnimation> onSelected;
  final Set<TextAnimation> exclude;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final a in TextAnimation.values)
            if (!exclude.contains(a))
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(label: Text(a.label), selected: a == selected, onSelected: (_) => onSelected(a)),
              ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color, required this.selected, required this.onTap, this.none = false});

  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final bool none;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: selected ? Palette.accent : Palette.outline, width: selected ? 3 : 1),
          ),
          child: none ? const Icon(Icons.block, size: 16, color: Palette.textMuted) : null,
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Stickers
// -----------------------------------------------------------------------------

class StickerPanel extends StatelessWidget {
  const StickerPanel({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    void add(StickerContent s) {
      controller.addSticker(s);
      closeHostSheet(context);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PanelSection(
          title: 'Emoji',
          child: Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final e in StickerContent.emojis)
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => add(StickerContent.emoji(e)),
                  child: SizedBox.square(
                    dimension: 46,
                    child: Center(child: Text(e, style: const TextStyle(fontSize: 30))),
                  ),
                ),
            ],
          ),
        ),
        PanelSection(
          title: 'Shapes',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final shape in StickerShape.values)
                for (final color in const [0xFFFFFFFF, 0xFFFFD54F, 0xFFFF5A6A, 0xFF7C5CFF])
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => add(StickerContent.shape(shape, color: color)),
                    child: SizedBox.square(
                      dimension: 40,
                      child: Icon(_shapeIcon(shape), color: Color(color), size: 32),
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }

  static IconData _shapeIcon(StickerShape s) => switch (s) {
    StickerShape.circle => Icons.circle,
    StickerShape.square => Icons.square,
    StickerShape.roundedSquare => Icons.rounded_corner,
    StickerShape.heart => Icons.favorite,
    StickerShape.star => Icons.star,
    StickerShape.arrow => Icons.arrow_forward,
  };
}

// -----------------------------------------------------------------------------
// Sounds
// -----------------------------------------------------------------------------

class SoundLibraryPanel extends StatefulWidget {
  const SoundLibraryPanel({super.key, required this.controller});

  final EditorController controller;

  @override
  State<SoundLibraryPanel> createState() => _SoundLibraryPanelState();
}

class _SoundLibraryPanelState extends State<SoundLibraryPanel> {
  final _library = service<SoundLibrary>();

  @override
  void dispose() {
    unawaited(_library.stopPreview());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget list(SoundCategory category) => ValueListenableBuilder<SoundItem?>(
      valueListenable: _library.playing,
      builder: (context, playing, _) => Column(
        children: [
          for (final item in SoundLibrary.items.where((i) => i.category == category))
            ListTile(
              dense: true,
              leading: IconButton(
                tooltip: playing == item ? 'Stop' : 'Preview',
                icon: Icon(playing == item ? Icons.stop_circle_outlined : Icons.play_circle_outline),
                onPressed: () => playing == item ? _library.stopPreview() : _library.preview(item),
              ),
              title: Text(item.name),
              trailing: FilledButton.tonal(
                onPressed: () async {
                  await _library.stopPreview();
                  await widget.controller.addSound(item);
                  if (context.mounted) closeHostSheet(context);
                },
                child: const Text('Add'),
              ),
            ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PanelSection(title: 'Music', child: list(SoundCategory.music)),
        PanelSection(title: 'Sound effects', child: list(SoundCategory.effect)),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Text(
            'All sounds are generated by the app and free to use.',
            style: TextStyle(fontSize: 12, color: Palette.textMuted),
          ),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Voice-over
// -----------------------------------------------------------------------------

class VoiceOverPanel extends StatefulWidget {
  const VoiceOverPanel({super.key, required this.controller});

  final EditorController controller;

  @override
  State<VoiceOverPanel> createState() => _VoiceOverPanelState();
}

class _VoiceOverPanelState extends State<VoiceOverPanel> {
  Timer? _meter;
  double _level = 0;
  final Stopwatch _elapsed = Stopwatch();

  @override
  void dispose() {
    _meter?.cancel();
    if (widget.controller.recordingFrom.value != null) unawaited(widget.controller.stopVoiceOver());
    super.dispose();
  }

  Future<void> _toggle() async {
    final c = widget.controller;
    if (c.recordingFrom.value != null) {
      _meter?.cancel();
      _elapsed.stop();
      await c.stopVoiceOver();
      if (mounted) closeHostSheet(context);
      return;
    }
    if (await c.startVoiceOver()) {
      _elapsed
        ..reset()
        ..start();
      _meter = Timer.periodic(const Duration(milliseconds: 80), (_) async {
        final level = await c.recordingLevel();
        if (mounted) setState(() => _level = level);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SignalBuilder<int?>(
      signal: widget.controller.recordingFrom,
      builder: (context, from, _) {
        final recording = from != null;
        return PanelSection(
          title: 'Voice-over',
          child: Column(
            children: [
              Text(
                recording
                    ? 'Recording… ${formatClock(_elapsed.elapsedMicroseconds, tenths: true)}'
                    : 'Records from the playhead (${formatClock(widget.controller.playheadUs.value)})',
                style: const TextStyle(color: Palette.textMuted),
              ),
              const SizedBox(height: 12),
              LinearProgressIndicator(value: recording ? _level.clamp(0, 1) : 0, minHeight: 6),
              const SizedBox(height: 16),
              GestureDetector(
                onTap: _toggle,
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: recording ? Colors.white : Palette.danger,
                    border: Border.all(color: Colors.white, width: 4),
                  ),
                  child: Icon(
                    recording ? Icons.stop : Icons.mic,
                    color: recording ? Palette.danger : Colors.white,
                    size: 32,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (recording)
                TextButton(
                  onPressed: () async {
                    _meter?.cancel();
                    await widget.controller.stopVoiceOver(keep: false);
                  },
                  child: const Text('Discard'),
                ),
            ],
          ),
        );
      },
    );
  }
}
