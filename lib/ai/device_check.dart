import 'package:just_video_engine/just_video_engine.dart';

import 'model_catalog.dart';

enum Fit {
  /// Fits the graphics card.
  good('Runs well'),

  /// Runs, but slowly: weights move between memory and the graphics card,
  /// or the graphics share the computer's memory.
  slow('Slow here'),

  /// Not enough memory, or nothing to run it on.
  no('Won\'t run here'),

  /// The graphics are not known yet: the runtime that lists them is not
  /// downloaded (or did not load).
  unknown('Not checked yet');

  const Fit(this.label);

  final String label;
}

class ModelFit {
  const ModelFit(this.fit, this.reason);

  final Fit fit;
  final String reason;
}

String formatBytes(int bytes) {
  if (bytes >= 1 << 30) {
    final gb = bytes / (1 << 30);
    return '${gb >= 10 ? gb.round() : gb.toStringAsFixed(1)} GB';
  }
  if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).round()} MB';
  return '${(bytes / 1024).ceil()} KB';
}

/// Whether [have] bytes meet a nominal size of [need]: a computer sold with
/// 32 GB reports about 31.7 GB to programs, an 8 GB graphics card about
/// 7.8 GB, and built-in graphics can reserve some of the memory.
bool _meets(int have, int need) => have >= need * 0.9;

/// How well [model] can run with what [support] reports.
///
/// The graphics card's total memory decides: other programs hold some of it
/// at any time, and the runtime moves weights to the computer's memory when
/// they do not fit, so less than [VideoModel.goodGpuBytes] still runs, only
/// slower.
ModelFit checkModel(VideoModel model, GenerationSupport support) {
  final ram = support.ramBytes;
  if (ram > 0 && !_meets(ram, model.minRamBytes)) {
    return ModelFit(Fit.no, 'Needs ${formatBytes(model.minRamBytes)} of memory; this device has ${formatBytes(ram)}.');
  }
  if (!support.runtimeLoaded) {
    // Without the runtime only memory is known.
    return ModelFit(Fit.unknown, support.reason ?? 'The graphics are checked once the runtime is downloaded.');
  }
  final gpu = support.bestGpu;
  if (gpu == null) {
    return const ModelFit(Fit.no, 'No graphics processor found that can run models.');
  }
  switch (gpu.kind) {
    case GenerationDeviceKind.gpu:
      if (_meets(gpu.totalBytes, model.goodGpuBytes)) {
        return ModelFit(Fit.good, '${gpu.description}: ${formatBytes(gpu.totalBytes)} of graphics memory.');
      }
      if (_meets(gpu.totalBytes, model.minGpuBytes)) {
        return ModelFit(
          Fit.slow,
          '${gpu.description} has ${formatBytes(gpu.totalBytes)}; '
          '${formatBytes(model.goodGpuBytes)} runs it comfortably. It works, more slowly.',
        );
      }
      return ModelFit(
        Fit.no,
        '${gpu.description} has ${formatBytes(gpu.totalBytes)} of graphics memory; '
        'at least ${formatBytes(model.minGpuBytes)} is needed.',
      );
    case GenerationDeviceKind.unifiedGpu:
      // Apple silicon shares fast memory with the graphics.
      final shared = gpu.totalBytes > 0 ? gpu.totalBytes : ram;
      if (_meets(shared, model.goodGpuBytes + model.minRamBytes ~/ 2)) {
        return ModelFit(Fit.good, '${gpu.description} with ${formatBytes(shared)} of shared memory.');
      }
      return ModelFit(Fit.slow, '${gpu.description}: shared memory makes larger models slow.');
    case GenerationDeviceKind.integratedGpu:
      return ModelFit(
        Fit.slow,
        '${gpu.description} is built into the processor: expect many minutes even for a short, small clip.',
      );
    case GenerationDeviceKind.cpu:
      return const ModelFit(Fit.no, 'Only the processor is available: far too slow for video.');
  }
}

/// Whether [runtime] suits this device (CUDA needs an NVIDIA card).
bool runtimeSuits(GenerationRuntime runtime, GenerationSupport support) {
  if (!runtime.nvidiaOnly) return true;
  return support.devices.any((d) => d.description.toUpperCase().contains('NVIDIA'));
}
