import 'package:flutter_test/flutter_test.dart';
import 'package:just_video_editor/ai/device_check.dart';
import 'package:just_video_editor/ai/model_catalog.dart';
import 'package:just_video_engine/just_video_engine.dart';

const _gib = 1 << 30;

GenerationSupport _with(List<GenerationDevice> devices, {int ram = 32 * _gib}) =>
    GenerationSupport(runtimeLoaded: true, devices: devices, ramBytes: ram);

GenerationDevice _gpu(String description, int gib, {GenerationDeviceKind kind = GenerationDeviceKind.gpu}) =>
    GenerationDevice(name: 'Vulkan0', description: description, kind: kind, totalBytes: gib * _gib);

void main() {
  group('checkModel', () {
    const small = ModelCatalog.wan21Small;
    const wan22 = ModelCatalog.wan22;

    test('is not checked before the runtime is downloaded', () {
      final fit = checkModel(small, const GenerationSupport.unavailable('No runtime', ramBytes: 32 * _gib));
      expect(fit.fit, Fit.unknown);
      expect(fit.reason, 'No runtime');
    });

    test('too little memory rules a model out, runtime or not', () {
      expect(checkModel(wan22, const GenerationSupport.unavailable('No runtime', ramBytes: 8 * _gib)).fit, Fit.no);
      expect(checkModel(wan22, _with([_gpu('RTX 4090', 24)], ram: 8 * _gib)).fit, Fit.no);
    });

    test('the graphics card memory decides', () {
      // An 8 GB laptop card: the small model fits, Wan 2.2 runs slowly.
      final laptop = _with([_gpu('RTX 4060 Laptop', 8)]);
      expect(checkModel(small, laptop).fit, Fit.good);
      expect(checkModel(wan22, laptop).fit, Fit.slow);
      expect(checkModel(wan22, _with([_gpu('RTX 4080', 16)])).fit, Fit.good);
      expect(checkModel(small, _with([_gpu('GTX 1050', 2)])).fit, Fit.no);
    });

    test('memory as programs see it meets the size it was sold as', () {
      // What this RTX 4060 laptop reports: 31.7 GB of memory, 7956 MiB of graphics memory.
      const ram = 32487 << 20;
      final laptop = GenerationSupport(
        runtimeLoaded: true,
        ramBytes: ram,
        devices: const [
          GenerationDevice(
            name: 'Vulkan0',
            description: 'NVIDIA GeForce RTX 4060 Laptop GPU',
            kind: GenerationDeviceKind.gpu,
            totalBytes: 7956 << 20,
          ),
        ],
      );
      // LTX needs 32 GB of memory and an 8 GB card, and is comfortable at 24 GB.
      expect(checkModel(ModelCatalog.ltx23, laptop).fit, Fit.slow);
      expect(checkModel(ModelCatalog.ltx23, const GenerationSupport.unavailable('', ramBytes: 16 << 30)).fit, Fit.no);
    });

    test('a dedicated card is preferred over the built-in graphics', () {
      final both = _with([
        _gpu('Intel UHD 770', 16, kind: GenerationDeviceKind.integratedGpu),
        _gpu('RTX 4060 Laptop', 8),
      ]);
      expect(both.bestGpu!.description, 'RTX 4060 Laptop');
      expect(checkModel(small, both).fit, Fit.good);
    });

    test('built-in graphics are slow, the processor alone will not do', () {
      expect(checkModel(small, _with([_gpu('Intel UHD', 0, kind: GenerationDeviceKind.integratedGpu)])).fit, Fit.slow);
      expect(checkModel(small, _with([_gpu('CPU', 0, kind: GenerationDeviceKind.cpu)])).fit, Fit.no);
      expect(checkModel(small, _with(const [])).fit, Fit.no);
    });

    test('shared memory counts on Apple silicon', () {
      final m3 = _with([_gpu('Apple M3 Max', 64, kind: GenerationDeviceKind.unifiedGpu)], ram: 64 * _gib);
      expect(checkModel(wan22, m3).fit, Fit.good);
      final m1 = _with([_gpu('Apple M1', 16, kind: GenerationDeviceKind.unifiedGpu)], ram: 16 * _gib);
      expect(checkModel(wan22, m1).fit, Fit.slow);
    });
  });

  test('CUDA suits NVIDIA cards only', () {
    final cuda = ModelCatalog.runtimes.firstWhere((r) => r.nvidiaOnly, orElse: () => ModelCatalog.runtimes.first);
    if (!cuda.nvidiaOnly) return; // No CUDA build on this platform.
    expect(runtimeSuits(cuda, _with([_gpu('NVIDIA GeForce RTX 4060', 8)])), isTrue);
    expect(runtimeSuits(cuda, _with([_gpu('AMD Radeon RX 7800 XT', 16)])), isFalse);
  });

  group('catalog', () {
    test('frames line up with each model', () {
      // Wan counts 4n+1 frames, LTX 8n+1.
      for (final m in ModelCatalog.models) {
        for (final s in [1.0, 2.0, m.maxSeconds.toDouble()]) {
          expect((m.framesFor(s) - 1) % m.frameStep, 0, reason: '${m.name} ${s}s');
        }
      }
      expect(ModelCatalog.wan21Small.framesFor(2), 33);
    });

    test('every quality has a size for every shape, in steps of 16', () {
      for (final m in ModelCatalog.models) {
        expect(m.qualities, isNotEmpty);
        for (final q in m.qualities) {
          expect(m.steps[q], isNotNull, reason: '${m.name} $q steps');
          for (final shape in VideoShape.values) {
            final (w, h) = m.sizes[q]![shape]!;
            expect(w % 16 == 0 && h % 16 == 0, isTrue, reason: '${m.name} $q $shape $w×$h');
          }
        }
      }
    });

    test('files are pinned and ids are unique', () {
      final byId = <String, ModelFile>{};
      for (final f in [for (final m in ModelCatalog.models) ...m.files, for (final r in ModelCatalog.runtimes) ...r.files]) {
        expect(f.bytes, greaterThan(0), reason: f.id);
        expect(f.sha256, matches(RegExp(r'^[0-9a-f]{64}$')), reason: f.id);
        final seen = byId.putIfAbsent(f.id, () => f);
        expect(seen.url, f.url, reason: 'two files share the id ${f.id}');
      }
      for (final m in ModelCatalog.models) {
        expect(ModelCatalog.byId(m.id), same(m));
        expect(m.licenses, isNotEmpty, reason: m.name);
      }
    });
  });
}
