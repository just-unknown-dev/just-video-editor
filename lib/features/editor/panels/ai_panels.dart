import 'dart:async';

import 'package:just_signals/just_signals.dart';
import 'package:just_video_engine/just_video_engine.dart';
import 'package:material_ui/material_ui.dart' hide Clip;

import '../../../app/theme.dart';
import '../../../widgets/host_sheet.dart';
import '../ai_tools.dart';
import '../color_editing.dart';
import '../editor_controller.dart';
import 'clip_panels.dart';
import 'color_panels.dart' show TypedSlider;

/// Shows the running analysis with its progress and a cancel button.
class AiTaskBanner extends StatelessWidget {
  const AiTaskBanner({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return SignalBuilder<AiTask?>(
      signal: controller.aiTask,
      builder: (context, task, _) {
        if (task == null) return const SizedBox.shrink();
        return Material(
          color: Palette.surfaceHigh,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
            child: ValueListenableBuilder<double>(
              valueListenable: task.progress,
              builder: (context, progress, _) => Row(
                children: [
                  const Icon(Icons.auto_fix_high, size: 18),
                  const SizedBox(width: 8),
                  Text('${task.label}… ${(progress * 100).round()}%'),
                  if (task.detail case final detail?)
                    Flexible(
                      flex: 2,
                      child: ValueListenableBuilder<String>(
                        valueListenable: detail,
                        builder: (context, text, _) => text.isEmpty
                            ? const SizedBox.shrink()
                            : Padding(
                                padding: const EdgeInsets.only(left: 8),
                                child: Text(
                                  text,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12, color: Palette.textMuted),
                                ),
                              ),
                      ),
                    ),
                  const SizedBox(width: 12),
                  Expanded(child: LinearProgressIndicator(value: progress > 0 ? progress : null)),
                  TextButton(onPressed: task.cancel, child: const Text('Cancel')),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AiAction extends StatelessWidget {
  const _AiAction({required this.icon, required this.title, required this.subtitle, required this.onTap});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: Palette.accentSoft,
        child: Icon(icon, color: Palette.accentText, size: 20),
      ),
      title: Text(title),
      subtitle: Text(subtitle, style: TextStyle(fontSize: 12, color: Palette.textMuted)),
      onTap: onTap,
    );
  }
}

/// On-device AI tools for the selected clip.
class AiClipPanel extends StatefulWidget {
  const AiClipPanel({super.key, required this.controller});

  final EditorController controller;

  @override
  State<AiClipPanel> createState() => _AiClipPanelState();
}

class _AiClipPanelState extends State<AiClipPanel> {
  EditorController get c => widget.controller;
  double _silenceDb = -38;

  /// Starts a tool and closes the sheet so the progress banner is visible.
  void _start(Future<void> Function() tool) {
    closeHostSheet(context);
    unawaited(tool());
  }

  @override
  Widget build(BuildContext context) {
    return SelectedClipBuilder(
      controller: c,
      builder: (context, clip, asset) {
        final video = asset?.kind == MediaKind.video;
        final sound = asset?.hasAudio ?? false;
        final overlay =
            !identical(c.current.findClip(clip.id)?.track, c.current.mainTrack) &&
            (clip.kind.isGraphic || (asset?.kind.isVisual ?? false));
        final matte = c.typedEffect(clip, EffectCatalog.matte.type);
        final denoise = c.typedEffect(clip, EffectCatalog.denoise.type);
        return PanelSection(
          title: 'AI tools · on device',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (video) ...[
                _AiAction(
                  icon: Icons.person_remove_outlined,
                  title: matte == null ? 'Remove background' : 'Redo background removal',
                  subtitle: 'Keeps the subject, makes the rest transparent',
                  onTap: () => _start(c.removeBackground),
                ),
                if (matte != null) ...[
                  TypedSlider(controller: c, clip: clip, spec: EffectCatalog.matte, paramKey: 'threshold'),
                  TypedSlider(controller: c, clip: clip, spec: EffectCatalog.matte, paramKey: 'softness'),
                  Row(
                    children: [
                      const Expanded(child: Text('Remove the subject instead', style: TextStyle(fontSize: 13))),
                      Switch(
                        value: matte.param('invert', c.localPlayhead(clip)) >= 0.5,
                        onChanged: (v) => c.setTypedParam(EffectCatalog.matte, 'invert', v ? 1 : 0),
                      ),
                      TextButton(
                        onPressed: () => c.removeTypedEffects([EffectCatalog.matte.type]),
                        child: const Text('Restore'),
                      ),
                    ],
                  ),
                ],
                _AiAction(
                  icon: Icons.center_focus_strong,
                  title: 'Auto reframe',
                  subtitle: 'Follows the main face to fit this canvas shape',
                  onTap: () => _start(c.autoReframe),
                ),
                _AiAction(
                  icon: Icons.view_week_outlined,
                  title: 'Split at scene changes',
                  subtitle: 'Cuts the clip wherever the shot changes',
                  onTap: () => _start(c.splitScenes),
                ),
              ],
              if (overlay)
                _AiAction(
                  icon: Icons.track_changes,
                  title: 'Track motion',
                  subtitle: 'Place it over something in the video at the playhead; it follows from there',
                  onTap: () => _start(c.trackMotion),
                ),
              if (clip.kind == ClipKind.text)
                _AiAction(
                  icon: Icons.record_voice_over_outlined,
                  title: 'Read aloud',
                  subtitle: 'Adds the text as speech at the clip\'s start',
                  onTap: () => _start(() => c.addSpeech(clip.text!.text, atUs: clip.startUs)),
                ),
              if (sound) ...[
                _AiAction(
                  icon: Icons.content_cut,
                  title: 'Remove silences',
                  subtitle: 'Cuts out pauses quieter than ${_silenceDb.round()} dB',
                  onTap: () => _start(() => c.removeSilences(thresholdDb: _silenceDb)),
                ),
                Row(
                  children: [
                    const SizedBox(width: 84, child: Text('Quiet below', style: TextStyle(fontSize: 13))),
                    Expanded(
                      child: Slider(
                        value: _silenceDb,
                        min: -55,
                        max: -25,
                        onChanged: (v) => setState(() => _silenceDb = v),
                      ),
                    ),
                    SizedBox(width: 52, child: Text('${_silenceDb.round()} dB', textAlign: TextAlign.right)),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor: Palette.accentSoft,
                          child: Icon(Icons.noise_aware, color: Palette.accentText, size: 20),
                        ),
                        title: Text('Noise reduction'),
                        subtitle: Text(
                          'Removes hiss, hum and room noise',
                          style: TextStyle(fontSize: 12, color: Palette.textMuted),
                        ),
                      ),
                    ),
                    Switch(value: denoise != null, onChanged: (on) => c.toggleTypedEffect(EffectCatalog.denoise, on)),
                  ],
                ),
                if (denoise != null)
                  TypedSlider(controller: c, clip: clip, spec: EffectCatalog.denoise, paramKey: 'amount'),
              ],
              if (!video && !sound && !overlay && clip.kind != ClipKind.text)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('No AI tools for this kind of clip yet.', style: TextStyle(color: Palette.textMuted)),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Generates captions from the speech in the project.
class CaptionsPanel extends StatefulWidget {
  const CaptionsPanel({super.key, required this.controller});

  final EditorController controller;

  @override
  State<CaptionsPanel> createState() => _CaptionsPanelState();
}

class _CaptionsPanelState extends State<CaptionsPanel> {
  String? _language;

  static const _languages = <String?, String>{
    null: 'Device language',
    'en-US': 'English (US)',
    'en-GB': 'English (UK)',
    'en-IN': 'English (India)',
    'hi-IN': 'Hindi',
    'es-ES': 'Spanish',
    'fr-FR': 'French',
    'de-DE': 'German',
    'pt-BR': 'Portuguese (Brazil)',
    'it-IT': 'Italian',
    'ja-JP': 'Japanese',
    'ko-KR': 'Korean',
    'zh-CN': 'Chinese (Mandarin)',
  };

  @override
  Widget build(BuildContext context) {
    return PanelSection(
      title: 'Auto captions',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Turns the speech on the main track and audio tracks into caption clips. '
            'Recognition runs on this device when it can (Android 13+).',
            style: TextStyle(fontSize: 13, color: Palette.textMuted),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String?>(
            initialValue: _language,
            decoration: const InputDecoration(labelText: 'Spoken language', border: OutlineInputBorder()),
            items: [for (final e in _languages.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => setState(() => _language = v),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () {
                closeHostSheet(context);
                unawaited(widget.controller.autoCaptions(language: _language));
              },
              icon: const Icon(Icons.closed_caption),
              label: const Text('Generate captions'),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// Text-to-speech with the device's voices.
class SpeechPanel extends StatefulWidget {
  const SpeechPanel({super.key, required this.controller, this.initialText = ''});

  final EditorController controller;
  final String initialText;

  @override
  State<SpeechPanel> createState() => _SpeechPanelState();
}

class _SpeechPanelState extends State<SpeechPanel> {
  late final _text = TextEditingController(text: widget.initialText);
  List<SpeechVoice> _voices = const [];
  SpeechVoice? _voice;
  double _rate = 1;
  double _pitch = 1;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_loadVoices());
  }

  Future<void> _loadVoices() async {
    try {
      final voices = await widget.controller.engine.speechVoices();
      if (!mounted) return;
      final locale = Localizations.maybeLocaleOf(context)?.toLanguageTag();
      setState(() {
        _voices = voices;
        _voice =
            voices.where((v) => v.offline && v.locale == locale).firstOrNull ??
            voices.where((v) => v.offline).firstOrNull;
        _loading = false;
      });
    } on Object {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PanelSection(
      title: 'Text to speech',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _text,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(hintText: 'What should be said?', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          if (_loading)
            const LinearProgressIndicator()
          else if (_voices.isEmpty)
            Text('No voices found; the device default is used.', style: TextStyle(color: Palette.textMuted))
          else
            DropdownButtonFormField<SpeechVoice>(
              initialValue: _voice,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Voice', border: OutlineInputBorder()),
              items: [
                for (final v in _voices)
                  DropdownMenuItem(
                    value: v,
                    child: Text(
                      '${v.language} · ${v.id}${v.offline ? '' : ' (online)'}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _voice = v),
            ),
          Row(
            children: [
              const SizedBox(width: 84, child: Text('Speed', style: TextStyle(fontSize: 13))),
              Expanded(
                child: Slider(value: _rate, min: 0.5, max: 2, onChanged: (v) => setState(() => _rate = v)),
              ),
              SizedBox(width: 44, child: Text('${_rate.toStringAsFixed(1)}x', textAlign: TextAlign.right)),
            ],
          ),
          Row(
            children: [
              const SizedBox(width: 84, child: Text('Pitch', style: TextStyle(fontSize: 13))),
              Expanded(
                child: Slider(value: _pitch, min: 0.5, max: 2, onChanged: (v) => setState(() => _pitch = v)),
              ),
              SizedBox(width: 44, child: Text(_pitch.toStringAsFixed(1), textAlign: TextAlign.right)),
            ],
          ),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () {
                final text = _text.text;
                closeHostSheet(context);
                unawaited(widget.controller.addSpeech(text, voice: _voice, rate: _rate, pitch: _pitch));
              },
              icon: const Icon(Icons.record_voice_over),
              label: const Text('Add to timeline'),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
