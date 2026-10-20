import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio_engine/just_audio_engine.dart';

import 'sound_library_io.dart' if (dart.library.js_interop) 'sound_library_web.dart' as impl;

enum SoundCategory { effect, music }

class SoundItem {
  const SoundItem(this.name, this.asset, this.category);

  final String name;
  final String asset;
  final SoundCategory category;
}

/// Built-in sound effects and music loops (synthesized by
/// `tool/generate_sounds.py`, so free of third-party licensing).
///
/// Previews play through just_audio_engine; adding one to a project copies
/// it out of the bundle into app storage so engines can read it as a file.
class SoundLibrary {
  SoundLibrary();

  static const items = [
    SoundItem('Whoosh', 'assets/sfx/whoosh.wav', SoundCategory.effect),
    SoundItem('Swoosh up', 'assets/sfx/swoosh_up.wav', SoundCategory.effect),
    SoundItem('Pop', 'assets/sfx/pop.wav', SoundCategory.effect),
    SoundItem('Click', 'assets/sfx/click.wav', SoundCategory.effect),
    SoundItem('Ding', 'assets/sfx/ding.wav', SoundCategory.effect),
    SoundItem('Chime', 'assets/sfx/chime.wav', SoundCategory.effect),
    SoundItem('Boom', 'assets/sfx/boom.wav', SoundCategory.effect),
    SoundItem('Clap', 'assets/sfx/clap.wav', SoundCategory.effect),
    SoundItem('Beep', 'assets/sfx/beep.wav', SoundCategory.effect),
    SoundItem('Riser', 'assets/sfx/riser.wav', SoundCategory.effect),
    SoundItem('Glitch', 'assets/sfx/glitch.wav', SoundCategory.effect),
    SoundItem('Cash', 'assets/sfx/cash.wav', SoundCategory.effect),
    SoundItem('Upbeat', 'assets/music/upbeat.wav', SoundCategory.music),
    SoundItem('Chill', 'assets/music/chill.wav', SoundCategory.music),
    SoundItem('Cinematic', 'assets/music/cinematic.wav', SoundCategory.music),
  ];

  final AudioEngine _audio = AudioEngine();
  String? _voice;

  /// Item currently previewing, if any.
  final ValueNotifier<SoundItem?> playing = ValueNotifier(null);

  Future<void> preview(SoundItem item) async {
    await stopPreview();
    playing.value = item;
    _voice = await _audio.playSfx(item.asset);
    if (_voice == null) playing.value = null;
  }

  Future<void> stopPreview() async {
    final voice = _voice;
    _voice = null;
    playing.value = null;
    if (voice != null) _audio.stopSfx(voice);
  }

  /// A file URI for [item] that engines can open.
  Future<String> materialize(SoundItem item) async {
    final data = await rootBundle.load(item.asset);
    return impl.writeSound(item.asset.split('/').last, data.buffer.asUint8List());
  }
}
