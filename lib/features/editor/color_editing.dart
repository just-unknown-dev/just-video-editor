import 'package:just_video_engine/just_video_engine.dart';

import 'editor_controller.dart';

/// Colour and compositing edits on the selected clip.
///
/// Grading effects are one-per-type ("typed"): the colour tools find a
/// clip's effect by its type, add it on first use, and drop it again once
/// every parameter is back to neutral.
extension ColorEditing on EditorController {
  /// Half a frame: how close the playhead must be to a keyframe to edit it.
  int get keyframeTolerance => current.settings.frameRate.frameDurationUs ~/ 2;

  Effect? typedEffect(Clip clip, String type) => clip.effects.where((e) => e.type == type).firstOrNull;

  /// The value of [key] of [spec] on [clip] at the playhead (its default if
  /// the clip doesn't have that effect).
  double typedParam(Clip clip, EffectSpec spec, String key) {
    final effect = typedEffect(clip, spec.type);
    if (effect != null) return effect.param(key, localPlayhead(clip));
    return spec.params.firstWhere((p) => p.key == key).defaultValue;
  }

  bool typedKeyframed(Clip clip, EffectSpec spec, String key) =>
      typedEffect(clip, spec.type)?.params[key]?.keyframeNear(localPlayhead(clip), toleranceUs: keyframeTolerance) !=
      null;

  void setTypedParam(EffectSpec spec, String key, double value) => setTypedParams(spec, {key: value});

  /// Sets several parameters of the clip's [spec] effect at the playhead.
  void setTypedParams(EffectSpec spec, Map<String, double> values) {
    final clip = selectedClip;
    if (clip == null) return;
    updateSelected(
      (c) {
        final local = localPlayhead(c);
        final existing = typedEffect(c, spec.type);
        var effect = existing ?? spec.create(newId('e'));
        for (final entry in values.entries) {
          final p = spec.params.firstWhere((p) => p.key == entry.key);
          final current = effect.params[entry.key] ?? AnimatedValue(p.defaultValue);
          effect = effect.withParam(entry.key, current.withValueAt(local, p.clamp(entry.value)));
        }
        return _withTyped(c, existing, _isNeutral(spec, effect) ? null : effect);
      },
      label: spec.label,
      coalesceKey: ('typed', clip.id, spec.type, values.keys.join(',')),
    );
  }

  /// Adds or removes a keyframe of [key] at the playhead.
  void toggleTypedKeyframe(EffectSpec spec, String key) {
    final clip = selectedClip;
    if (clip == null) return;
    updateSelected((c) {
      final local = localPlayhead(c);
      final existing = typedEffect(c, spec.type);
      final effect = existing ?? spec.create(newId('e'));
      final p = spec.params.firstWhere((p) => p.key == key);
      final value = effect.params[key] ?? AnimatedValue(p.defaultValue);
      final next = value.keyframeNear(local, toleranceUs: keyframeTolerance) != null
          ? value.removeKeyframeNear(local, toleranceUs: keyframeTolerance)
          : value.setKeyframe(local, value.at(local));
      return _withTyped(c, existing, effect.withParam(key, next));
    }, label: 'Keyframe');
  }

  /// Removes the clip's effects of these types.
  void removeTypedEffects(Iterable<String> types) {
    final set = types.toSet();
    updateSelected(
      (c) => c.copyWith(
        effects: [
          for (final e in c.effects)
            if (!set.contains(e.type)) e,
        ],
      ),
      label: 'Reset',
    );
  }

  /// Applies a LUT look (null removes it), keeping the current intensity.
  void setLook(String? resource) => updateSelected((c) {
    final existing = typedEffect(c, EffectCatalog.lut.type);
    if (resource == null) return _withTyped(c, existing, null);
    final effect = (existing ?? EffectCatalog.lut.create(newId('e'))).copyWith(resource: resource);
    return _withTyped(c, existing, effect);
  }, label: resource == null ? 'Remove look' : 'Look');

  /// Turns a key effect on (with its defaults) or off.
  void toggleTypedEffect(EffectSpec spec, bool on) => updateSelected((c) {
    final existing = typedEffect(c, spec.type);
    if (on == (existing != null)) return c;
    return _withTyped(c, existing, on ? spec.create(newId('e')) : null);
  }, label: spec.label);

  Clip _withTyped(Clip c, Effect? existing, Effect? next) {
    if (existing == null) return next == null ? c : c.copyWith(effects: [...c.effects, next]);
    return c.copyWith(
      effects: [
        for (final e in c.effects)
          if (e.id != existing.id) e else ?next,
      ],
    );
  }

  /// Tone and grading effects vanish once nothing is left to do.
  bool _isNeutral(EffectSpec spec, Effect effect) {
    final droppable =
        spec.category == EffectCategory.adjust ||
        spec == EffectCatalog.hsl ||
        spec == EffectCatalog.curves ||
        spec == EffectCatalog.wheels;
    if (!droppable) return false;
    for (final p in spec.params) {
      final v = effect.params[p.key];
      if (v == null) continue;
      if (v.isAnimated || (v.value - p.defaultValue).abs() > 1e-6) return false;
    }
    return true;
  }

  // ---------------------------------------------------------------------------
  // Mask and blend
  // ---------------------------------------------------------------------------

  void setMask(ClipMask? mask) =>
      updateSelected((c) => c.copyWith(mask: mask), label: mask == null ? 'Remove mask' : 'Mask');

  /// Edits the mask at the playhead ([update] gets the clip-local time).
  void updateMask(ClipMask Function(ClipMask m, int localUs) update, {Object? coalesceKey}) {
    final clip = selectedClip;
    if (clip?.mask == null) return;
    updateSelected(
      (c) => c.copyWith(mask: update(c.mask!, localPlayhead(c))),
      label: 'Mask',
      coalesceKey: coalesceKey ?? ('mask', clip!.id),
    );
  }

  void setBlend(LayerBlend blend) => updateSelected((c) => c.copyWith(blend: blend), label: 'Blend ${blend.label}');

  void addAdjustmentLayer() {
    final add = AddGraphic.adjustment(atUs: playheadUs.value);
    execute(add, select: {add.clipId});
  }
}
