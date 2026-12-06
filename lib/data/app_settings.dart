import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:just_storage/just_storage.dart';
import 'package:just_video_engine/just_video_engine.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

/// User preferences, persisted with just_storage.
class AppSettings {
  AppSettings._(this._storage);

  static Future<AppSettings> open() async {
    final settings = AppSettings._(await JustStorage.standard());
    await settings._load();
    return settings;
  }

  final JustStandardStorage _storage;

  /// Canvas shape preselected for new projects.
  final ValueNotifier<AspectPreset> defaultAspect = ValueNotifier(AspectPreset.portrait9x16);

  /// Export resolution (short side), frame rate and quality last used.
  final ValueNotifier<int> exportShortSide = ValueNotifier(1080);
  final ValueNotifier<int> exportFrameRate = ValueNotifier(30);
  final ValueNotifier<String> exportQuality = ValueNotifier('recommended');

  /// Snap edges while dragging on the timeline.
  final ValueNotifier<bool> snapping = ValueNotifier(true);

  /// Imported LUTs as `name|uri` entries.
  final ValueNotifier<List<String>> importedLooks = ValueNotifier(const []);

  /// Light, dark, or as the system is set.
  final ValueNotifier<ThemeMode> themeMode = ValueNotifier(ThemeMode.system);

  /// The editor workspace last used on wide screens.
  final ValueNotifier<String> workspace = ValueNotifier('edit');

  /// Panel split positions by workspace and splitter (fractions 0..1).
  final ValueNotifier<Map<String, double>> panelSplits = ValueNotifier(const {});

  Future<void> _load() async {
    final aspect = await _storage.read('defaultAspect');
    defaultAspect.value = AspectPreset.values.firstWhere(
      (a) => a.name == aspect,
      orElse: () => AspectPreset.portrait9x16,
    );
    exportShortSide.value = int.tryParse(await _storage.read('exportShortSide') ?? '') ?? 1080;
    exportFrameRate.value = int.tryParse(await _storage.read('exportFrameRate') ?? '') ?? 30;
    exportQuality.value = await _storage.read('exportQuality') ?? 'recommended';
    snapping.value = (await _storage.read('snapping')) != 'false';
    try {
      importedLooks.value = [
        for (final e in jsonDecode(await _storage.read('importedLooks') ?? '[]') as List) e as String,
      ];
    } on FormatException {
      importedLooks.value = const [];
    }

    final mode = await _storage.read('themeMode');
    themeMode.value = ThemeMode.values.firstWhere((m) => m.name == mode, orElse: () => ThemeMode.system);
    workspace.value = await _storage.read('workspace') ?? 'edit';
    try {
      panelSplits.value = {
        for (final e in (jsonDecode(await _storage.read('panelSplits') ?? '{}') as Map).entries)
          e.key as String: (e.value as num).toDouble(),
      };
    } on FormatException {
      panelSplits.value = const {};
    }

    defaultAspect.addListener(() => _storage.write('defaultAspect', defaultAspect.value.name));
    exportShortSide.addListener(() => _storage.write('exportShortSide', '${exportShortSide.value}'));
    exportFrameRate.addListener(() => _storage.write('exportFrameRate', '${exportFrameRate.value}'));
    exportQuality.addListener(() => _storage.write('exportQuality', exportQuality.value));
    snapping.addListener(() => _storage.write('snapping', '${snapping.value}'));
    importedLooks.addListener(() => _storage.write('importedLooks', jsonEncode(importedLooks.value)));
    themeMode.addListener(() => _storage.write('themeMode', themeMode.value.name));
    workspace.addListener(() => _storage.write('workspace', workspace.value));
    panelSplits.addListener(() => _storage.write('panelSplits', jsonEncode(panelSplits.value)));
  }
}
