import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:just_video_core/just_video_core.dart';
import 'package:just_video_engine/just_video_engine.dart';

import '../data/app_settings.dart';
import 'look_files_io.dart' if (dart.library.js_interop) 'look_files_web.dart' as files;

/// A colour look: a `.cube` LUT, bundled or imported by the user.
@immutable
class Look {
  const Look(this.name, this.resource, {this.builtIn = true});

  final String name;

  /// What a `color.lut` effect stores: `asset:<key>` or a file URI.
  final String resource;
  final bool builtIn;

  @override
  bool operator ==(Object other) => other is Look && other.resource == resource;

  @override
  int get hashCode => resource.hashCode;
}

/// Bundled and imported looks, with previews of how they colour a frame.
class LookLibrary {
  LookLibrary(this._engine, this._settings);

  final VideoEngine _engine;
  final AppSettings _settings;

  static const builtIn = [
    Look('Teal & orange', 'asset:assets/luts/teal_orange.cube'),
    Look('Film', 'asset:assets/luts/film.cube'),
    Look('Noir', 'asset:assets/luts/noir.cube'),
    Look('Vintage', 'asset:assets/luts/vintage.cube'),
    Look('Golden', 'asset:assets/luts/golden.cube'),
    Look('Moody', 'asset:assets/luts/moody.cube'),
    Look('Vivid', 'asset:assets/luts/vivid.cube'),
    Look('Pastel', 'asset:assets/luts/pastel.cube'),
    Look('Cyberpunk', 'asset:assets/luts/cyberpunk.cube'),
    Look('Bleach', 'asset:assets/luts/bleach.cube'),
    Look('Warm', 'asset:assets/luts/warm.cube'),
    Look('Cool', 'asset:assets/luts/cool.cube'),
  ];

  /// Looks the user imported (persisted in [AppSettings.importedLooks]).
  List<Look> get imported => [
    for (final entry in _settings.importedLooks.value)
      if (entry.indexOf('|') case final i when i > 0)
        Look(entry.substring(0, i), entry.substring(i + 1), builtIn: false),
  ];

  List<Look> get all => [...builtIn, ...imported];

  ValueListenable<List<String>> get changes => _settings.importedLooks;

  /// Display name for a `color.lut` resource.
  String nameOf(String resource) =>
      all.where((l) => l.resource == resource).firstOrNull?.name ?? resource.split('/').last.replaceAll('.cube', '');

  /// Lets the user pick a `.cube` file, checks it parses, and adds it.
  Future<Look?> import() async {
    final picked = await _engine.importFile(directory: 'luts', extensions: const ['cube']);
    if (picked == null) return null;
    final lut = await cube(picked.uri);
    if (lut == null) throw const FormatException('That file is not a 3D .cube LUT');
    final look = Look(lut.title?.isNotEmpty == true ? lut.title! : picked.name, picked.uri, builtIn: false);
    _settings.importedLooks.value = [..._settings.importedLooks.value, '${look.name}|${look.resource}'];
    return look;
  }

  void remove(Look look) {
    _settings.importedLooks.value = [
      for (final e in _settings.importedLooks.value)
        if (!e.endsWith('|${look.resource}')) e,
    ];
  }

  final Map<String, Future<CubeLut?>> _cubes = {};

  /// The parsed LUT for [resource] (cached), or null if it can't be read.
  Future<CubeLut?> cube(String resource) => _cubes.putIfAbsent(resource, () async {
    try {
      final text = resource.startsWith('asset:')
          ? await rootBundle.loadString(resource.substring(6))
          : await files.readFileUri(resource);
      return text == null ? null : await compute(CubeLut.parse, text);
    } on Object {
      return null;
    }
  });

  // ---------------------------------------------------------------------------
  // Previews
  // ---------------------------------------------------------------------------

  final Map<String, ui.Image> _previews = {};
  final Set<String> _rendering = {};

  /// Notifies as previews finish.
  final ValueNotifier<int> previewsReady = ValueNotifier(0);

  /// [look] applied to [source] (identified by [sourceKey]); null until rendered.
  ui.Image? preview(Look look, ui.Image source, String sourceKey) {
    final key = '${look.resource}|$sourceKey';
    final cached = _previews[key];
    if (cached != null) return cached;
    if (_rendering.add(key)) unawaited(_render(key, look, source));
    return null;
  }

  Future<void> _render(String key, Look look, ui.Image source) async {
    try {
      final lut = await cube(look.resource);
      final data = await source.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (lut == null || data == null) return;
      final pixels = await compute(_applyLut, (lut.size, lut.data, Uint8List.fromList(data.buffer.asUint8List())));
      final completer = Completer<ui.Image>();
      ui.decodeImageFromPixels(pixels, source.width, source.height, ui.PixelFormat.rgba8888, completer.complete);
      if (_previews.length > 120) _previews.remove(_previews.keys.first)?.dispose();
      _previews[key] = await completer.future;
      previewsReady.value++;
    } finally {
      _rendering.remove(key);
    }
  }

  static Uint8List _applyLut((int, Float32List, Uint8List) args) {
    final (size, data, pixels) = args;
    CubeLut(size, data).applyToRgba(pixels);
    return pixels;
  }
}

/// A colourful stand-in frame for looks on clips without a picture (solids,
/// adjustment layers): a hue sweep across, bright to dark down.
Future<ui.Image> sampleFrame({int width = 160, int height = 90}) {
  final pixels = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    final v = 1 - y / (height - 1) * 0.85;
    for (var x = 0; x < width; x++) {
      final h = x / width * 6;
      final i = h.floor() % 6;
      final f = h - h.floor();
      final rgb = switch (i) {
        0 => (1.0, f, 0.0),
        1 => (1 - f, 1.0, 0.0),
        2 => (0.0, 1.0, f),
        3 => (0.0, 1 - f, 1.0),
        4 => (f, 0.0, 1.0),
        _ => (1.0, 0.0, 1 - f),
      };
      // Mix towards grey so mid tones are represented too.
      final o = (y * width + x) * 4;
      pixels[o] = ((rgb.$1 * 0.7 + 0.15) * v * 255).round();
      pixels[o + 1] = ((rgb.$2 * 0.7 + 0.15) * v * 255).round();
      pixels[o + 2] = ((rgb.$3 * 0.7 + 0.15) * v * 255).round();
      pixels[o + 3] = 255;
    }
  }
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(pixels, width, height, ui.PixelFormat.rgba8888, completer.complete);
  return completer.future;
}
