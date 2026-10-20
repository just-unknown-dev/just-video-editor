import 'dart:math' as math;
import 'dart:typed_data';

/// Finds beats in audio peak data (energy-onset detection).
///
/// Works on the coarse peak envelope the engine already extracts for
/// waveforms: an onset is a rise in energy well above the local average,
/// with a refractory gap so one hit is not counted twice.
abstract final class BeatDetector {
  /// Beat times in microseconds of the source.
  static List<int> detect(Uint8List peaks, int peaksPerSecond, {double sensitivity = 1.4, int minGapMs = 250}) {
    if (peaks.length < peaksPerSecond) return const [];
    final energy = Float64List(peaks.length);
    for (var i = 0; i < peaks.length; i++) {
      final v = peaks[i] / 255.0;
      energy[i] = v * v;
    }
    // Onset strength: positive change in energy.
    final flux = Float64List(peaks.length);
    for (var i = 1; i < peaks.length; i++) {
      flux[i] = math.max(0, energy[i] - energy[i - 1]);
    }
    final window = math.max(4, peaksPerSecond ~/ 2);
    final minGap = (minGapMs * peaksPerSecond / 1000).round();
    final beats = <int>[];
    var last = -minGap;
    double windowSum = 0;
    for (var i = 0; i < math.min(window, flux.length); i++) {
      windowSum += flux[i];
    }
    for (var i = 0; i < flux.length; i++) {
      final lo = i - window ~/ 2;
      final hi = i + window ~/ 2;
      if (hi < flux.length) windowSum += flux[hi];
      if (lo - 1 >= 0) windowSum -= flux[lo - 1];
      final count = math.min(flux.length - 1, hi) - math.max(0, lo) + 1;
      final mean = windowSum / count;
      final isPeak =
          flux[i] > mean * sensitivity + 0.002 &&
          (i == 0 || flux[i] >= flux[i - 1]) &&
          (i == flux.length - 1 || flux[i] >= flux[i + 1]);
      if (isPeak && i - last >= minGap) {
        beats.add((i * 1000000 / peaksPerSecond).round());
        last = i;
      }
    }
    return beats;
  }
}
