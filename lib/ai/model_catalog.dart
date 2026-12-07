/// The open video models and generation runtimes the app can download.
///
/// Every file is pinned to a revision with its size and SHA-256, so a
/// download is checked before use and the catalog never changes under the
/// user. Files shared by several models (text encoders, decoders) download
/// once.
library;

const _gb = 1 << 30;

/// What a model can start from.
enum VideoMode {
  /// A written description.
  text('From text'),

  /// A picture, which becomes the first frame.
  picture('From a picture'),

  /// The last frame of a clip, continued.
  extend('Continue a clip');

  const VideoMode(this.label);

  final String label;
}

/// Output size and effort.
enum VideoQuality {
  draft('Draft'),
  standard('Standard'),
  high('High');

  const VideoQuality(this.label);

  final String label;
}

enum VideoShape {
  landscape('Landscape'),
  portrait('Portrait'),
  square('Square');

  const VideoShape(this.label);

  final String label;
}

class ModelLicense {
  const ModelLicense({required this.name, required this.url, required this.summary});

  final String name;
  final String url;

  /// Plain-language gist; the full text at [url] is what applies.
  final String summary;

  static const apache2 = ModelLicense(
    name: 'Apache 2.0',
    url: 'https://www.apache.org/licenses/LICENSE-2.0',
    summary: 'Free to use, change and share, also commercially. Keep the license notice when you share the files.',
  );

  static const mit = ModelLicense(
    name: 'MIT',
    url: 'https://github.com/madebyollin/taehv/blob/main/LICENSE',
    summary: 'Free to use, change and share, also commercially.',
  );

  static const ltx2 = ModelLicense(
    name: 'LTX-2 Community License',
    url: 'https://github.com/Lightricks/LTX-2/blob/main/LICENSE-2',
    summary:
        'Free to use. Companies with US\$10 million or more in yearly revenue need a separate commercial '
        'agreement with Lightricks. Use restrictions apply (Attachment A). Lightricks claims no rights in the '
        'videos you make.',
  );

  static const gemma = ModelLicense(
    name: 'Gemma Terms of Use',
    url: 'https://ai.google.dev/gemma/terms',
    summary:
        'Free to use, also commercially, within Google\'s Gemma Prohibited Use Policy. Used here as the text '
        'encoder of LTX-2.3.',
  );
}

/// One downloadable file.
class ModelFile {
  const ModelFile({required this.id, required this.url, required this.bytes, required this.sha256});

  /// Hugging Face file at a pinned revision.
  const ModelFile.hf({
    required this.id,
    required String repo,
    required String revision,
    required String path,
    required this.bytes,
    required this.sha256,
  }) : url = 'https://huggingface.co/$repo/resolve/$revision/$path';

  /// Stable key: a file is stored under it, so models share it.
  final String id;
  final String url;
  final int bytes;
  final String sha256;

  String get fileName => Uri.parse(url).pathSegments.last;

  bool get isArchive => fileName.endsWith('.zip');

  bool get fromHuggingFace => Uri.parse(url).host == 'huggingface.co';
}

/// A build of the generation runtime (stable-diffusion.cpp with ggml).
class GenerationRuntime {
  const GenerationRuntime({
    required this.id,
    required this.name,
    required this.description,
    required this.platform,
    required this.files,
    this.nvidiaOnly = false,
  });

  final String id;
  final String name;
  final String description;

  /// `windows`, `linux` or `macos`.
  final String platform;

  /// Archives unpacked into one folder.
  final List<ModelFile> files;

  /// Needs an NVIDIA graphics card (CUDA).
  final bool nvidiaOnly;

  int get bytes => files.fold(0, (s, f) => s + f.bytes);
}

/// The family decides which files a model needs and how frames line up.
enum ModelFamily { wan, ltx }

class VideoModel {
  const VideoModel({
    required this.id,
    required this.name,
    required this.maker,
    required this.summary,
    required this.family,
    required this.modes,
    required this.licenses,
    required this.diffusion,
    required this.fps,
    required this.frameStep,
    required this.maxSeconds,
    required this.sizes,
    required this.steps,
    required this.cfgScale,
    required this.minRamBytes,
    required this.minGpuBytes,
    required this.goodGpuBytes,
    this.textEncoder,
    this.llm,
    this.connectors,
    this.vae,
    this.tinyVae,
    this.audioVae,
    this.flowShift,
    this.negativePrompt = '',
    this.experimental = false,
    this.note,
  });

  final String id;
  final String name;
  final String maker;
  final String summary;
  final ModelFamily family;
  final Set<VideoMode> modes;
  final List<ModelLicense> licenses;

  final ModelFile diffusion;
  final ModelFile? textEncoder;
  final ModelFile? llm;
  final ModelFile? connectors;
  final ModelFile? vae;

  /// Fast decoder, used instead of [vae] unless the full one is asked for.
  final ModelFile? tinyVae;
  final ModelFile? audioVae;

  final int fps;

  /// Frame counts are `frameStep * n + 1`.
  final int frameStep;
  final int maxSeconds;

  /// Width × height by quality and shape (multiples of the model's grid).
  final Map<VideoQuality, Map<VideoShape, (int, int)>> sizes;

  /// Sampling steps by quality.
  final Map<VideoQuality, int> steps;
  final double cfgScale;
  final double? flowShift;
  final String negativePrompt;

  /// Computer memory needed at all.
  final int minRamBytes;

  /// Graphics memory below which it does not run well (weights move back
  /// and forth), and from which it runs comfortably.
  final int minGpuBytes;
  final int goodGpuBytes;

  /// Not yet tried on real hardware with this app.
  final bool experimental;
  final String? note;

  bool get makesSound => audioVae != null;

  List<ModelFile> get files => [diffusion, ?textEncoder, ?llm, ?connectors, ?vae, ?tinyVae, ?audioVae];

  int get bytes => files.fold(0, (s, f) => s + f.bytes);

  Set<VideoQuality> get qualities => sizes.keys.toSet();

  /// Frames for about [seconds] at [fps], as the model counts them.
  int framesFor(double seconds) {
    final n = (seconds * fps / frameStep).round().clamp(1, maxSeconds * fps ~/ frameStep);
    return n * frameStep + 1;
  }
}

// -----------------------------------------------------------------------------
// Files
// -----------------------------------------------------------------------------

abstract final class ModelFiles {
  static const umt5Q4 = ModelFile.hf(
    id: 'umt5-xxl-q4km',
    repo: 'city96/umt5-xxl-encoder-gguf',
    revision: 'b535255bee98c2b0a59ea7c0ae2dcd0c6657b3b7',
    path: 'umt5-xxl-encoder-Q4_K_M.gguf',
    bytes: 3655145312,
    sha256: '17cf97a5bbbc60a646d6105b832b6f657ce904a8a1ad970e4b59df0c67584a40',
  );

  static const wan21T2v13bQ8 = ModelFile.hf(
    id: 'wan21-t2v-1.3b-q8',
    repo: 'off-grid-ai/Wan2.1-T2V-1.3B-GGUF',
    revision: '1ba777b2426d5717dd0fddb1100078604a9d4667',
    path: 'Wan2.1-T2V-1.3B-Q8_0.gguf',
    bytes: 1519435360,
    sha256: 'de0eb6b6b75abe801b59d7b2004ecc0ca424d4ed0eeb9eed34f0d8aaf321f888',
  );

  static const wan21Vae = ModelFile.hf(
    id: 'wan21-vae',
    repo: 'Comfy-Org/Wan-2.1',
    revision: 'd6258323e18f14c60d37899da97ca555f3118259',
    path: 'split_files/vae/wan_2.1_vae.safetensors',
    bytes: 253815318,
    sha256: '2fc39d31359a4b0a64f55876d8ff7fa8d780956ae2cb13463b0223e15148976b',
  );

  static const taew21 = ModelFile(
    id: 'taew2_1',
    url: 'https://github.com/madebyollin/taehv/raw/0ad83bb8fdc48e9e94138704e939d500a3b43660/safetensors/taew2_1.safetensors',
    bytes: 22642902,
    sha256: '04766eac0221b5390b985ae3fdcca652cbb4b1e8b82b28ea7ff89dfad1b1a93f',
  );

  static const wan22Ti2v5bQ4 = ModelFile.hf(
    id: 'wan22-ti2v-5b-q4km',
    repo: 'QuantStack/Wan2.2-TI2V-5B-GGUF',
    revision: '57437632ddd08bdcbd1508c866aa22e126ed51d2',
    path: 'Wan2.2-TI2V-5B-Q4_K_M.gguf',
    bytes: 3433116000,
    sha256: '95b19697b7f98e65b0a543640e9ca7b4dfec32e2a6e3731e8e10708be52655e2',
  );

  static const wan22Vae = ModelFile.hf(
    id: 'wan22-vae',
    repo: 'Comfy-Org/Wan-2.2',
    revision: '5df3a4a3ed0628002308022198249dbbbd045d09',
    path: 'split_files/vae/wan2.2_vae.safetensors',
    bytes: 1409400960,
    sha256: 'e40321bd36b9709991dae2530eb4ac303dd168276980d3e9bc4b6e2b75fed156',
  );

  static const taew22 = ModelFile(
    id: 'taew2_2',
    url: 'https://github.com/madebyollin/taehv/raw/fa579a9a726b0a55951998d73e309bfdf0abd342/safetensors/taew2_2.safetensors',
    bytes: 22848048,
    sha256: 'b84609b2a133d48434bd9636bfcb44bf05168dc436e2d3cecf26256faa1f5325',
  );

  static const _ltxRepo = 'unsloth/LTX-2.3-GGUF';
  static const _ltxRevision = '96e8ed4925ead3db9ff4d0084f165ef6a74f28d0';

  static const ltx23Q4 = ModelFile.hf(
    id: 'ltx23-22b-q4km',
    repo: _ltxRepo,
    revision: _ltxRevision,
    path: 'ltx-2.3-22b-dev-UD-Q4_K_M.gguf',
    bytes: 16506438688,
    sha256: 'a6983fcf16cda13ec6dc22711dae47fa7cf160204d5a3b42b0c09d1f13fc853b',
  );

  static const ltx23VideoVae = ModelFile.hf(
    id: 'ltx23-video-vae',
    repo: _ltxRepo,
    revision: _ltxRevision,
    path: 'vae/ltx-2.3-22b-dev_video_vae.safetensors',
    bytes: 1452256522,
    sha256: '8732bb70cf4343541815f45c9f90f5ff0519d679bd63483afc27bf79a08d3f4e',
  );

  static const ltx23AudioVae = ModelFile.hf(
    id: 'ltx23-audio-vae',
    repo: _ltxRepo,
    revision: _ltxRevision,
    path: 'vae/ltx-2.3-22b-dev_audio_vae.safetensors',
    bytes: 364853140,
    sha256: 'd7711812d9387ce940c2cd5d65a4f5a1e57bf6087cf618d89b56dd3c722c4dea',
  );

  static const ltx23Connectors = ModelFile.hf(
    id: 'ltx23-connectors',
    repo: _ltxRepo,
    revision: _ltxRevision,
    path: 'text_encoders/ltx-2.3-22b-dev_embeddings_connectors.safetensors',
    bytes: 2312144712,
    sha256: 'a5c5148788d8d9d5d1e650e4cbf3502a46a2f7f975ce70c59082732c8905a8ae',
  );

  static const gemma3_12bQat = ModelFile.hf(
    id: 'gemma3-12b-qat-q4kxl',
    repo: 'unsloth/gemma-3-12b-it-qat-GGUF',
    revision: '858acec7ec0541a46c39985c95d3b52d8f3ab183',
    path: 'gemma-3-12b-it-qat-UD-Q4_K_XL.gguf',
    bytes: 7432229248,
    sha256: 'da98f81c86916ed1c76b3eeda56b25cb7b8352b01093e2edb8028110fe2cb53b',
  );
}

// -----------------------------------------------------------------------------
// Catalog
// -----------------------------------------------------------------------------

abstract final class ModelCatalog {
  static const _sdRelease = 'https://github.com/leejet/stable-diffusion.cpp/releases/download/master-1202-825c96f';

  static const runtimes = <GenerationRuntime>[
    GenerationRuntime(
      id: 'sd-win-vulkan',
      name: 'Standard (Vulkan)',
      description: 'Runs on NVIDIA, AMD and Intel graphics.',
      platform: 'windows',
      files: [
        ModelFile(
          id: 'sd-825c96f-win-vulkan',
          url: '$_sdRelease/sd-master-825c96f-bin-win-vulkan-x64.zip',
          bytes: 32512225,
          sha256: '0b856088d958a88bc0abcd974b2a2e018c1967cd0414fecd4107e2af6e3156ee',
        ),
      ],
    ),
    GenerationRuntime(
      id: 'sd-win-cuda12',
      name: 'NVIDIA (CUDA)',
      description: 'Faster on NVIDIA graphics cards, mostly when turning frames into pictures. A large download.',
      platform: 'windows',
      nvidiaOnly: true,
      files: [
        ModelFile(
          id: 'sd-825c96f-win-cuda12',
          url: '$_sdRelease/sd-master-825c96f-bin-win-cuda12-x64.zip',
          bytes: 429643071,
          sha256: '082c34c77d091c05c8d4009dda274efb934690a25be624e7d5e8fcf034d65bd1',
        ),
        ModelFile(
          id: 'sd-825c96f-win-cudart12',
          url: '$_sdRelease/cudart-sd-bin-win-cu12-x64.zip',
          bytes: 563452046,
          sha256: 'fe20366827d357c00797eebb58244dddab7fd9a348d70090c3871004c320f38d',
        ),
      ],
    ),
    GenerationRuntime(
      id: 'sd-linux-vulkan',
      name: 'Standard (Vulkan)',
      description: 'Runs on NVIDIA, AMD and Intel graphics.',
      platform: 'linux',
      files: [
        ModelFile(
          id: 'sd-825c96f-linux-vulkan',
          url: '$_sdRelease/sd-master-825c96f-bin-Linux-Ubuntu-26.04-x86_64-vulkan.zip',
          bytes: 50866642,
          sha256: 'ece1d9a3332409e36a276083633f48caeefaf06501895552c298ce712dec4261',
        ),
      ],
    ),
    GenerationRuntime(
      id: 'sd-macos-metal',
      name: 'Standard (Metal)',
      description: 'Runs on Apple silicon.',
      platform: 'macos',
      files: [
        ModelFile(
          id: 'sd-825c96f-macos-arm64',
          url: '$_sdRelease/sd-master-825c96f-bin-Darwin-macOS-26.7.2-arm64.zip',
          bytes: 47990314,
          sha256: 'ff7f8fd5fc722ec9d24653c7bca32f9b481d13daabdb5db6a6fd90feef1fb74c',
        ),
      ],
    ),
  ];

  static List<GenerationRuntime> runtimesFor(String platform) => [
    for (final r in runtimes)
      if (r.platform == platform) r,
  ];

  /// The usual negative prompt for Wan (it was trained with Chinese ones).
  static const _wanNegative =
      '色调艳丽，过曝，静态，细节模糊不清，字幕，风格，作品，画作，画面，静止，整体发灰，最差质量，低质量，JPEG压缩残留，丑陋的，残缺的，'
      '多余的手指，画得不好的手部，画得不好的脸部，畸形的，毁容的，形态畸形的肢体，手指融合，静止不动的画面，杂乱的背景，三条腿，背景人很多，倒着走';

  static const wan21Small = VideoModel(
    id: 'wan21-t2v-1.3b',
    name: 'Wan 2.1 Small',
    maker: 'Wan (Alibaba)',
    summary: 'Quick text-to-video at 480p. The lightest model: fits 6 GB graphics cards.',
    family: ModelFamily.wan,
    modes: {VideoMode.text},
    licenses: [ModelLicense.apache2, ModelLicense.mit],
    diffusion: ModelFiles.wan21T2v13bQ8,
    textEncoder: ModelFiles.umt5Q4,
    vae: ModelFiles.wan21Vae,
    tinyVae: ModelFiles.taew21,
    fps: 16,
    frameStep: 4,
    maxSeconds: 5,
    sizes: {
      VideoQuality.draft: {
        VideoShape.landscape: (640, 368),
        VideoShape.portrait: (368, 640),
        VideoShape.square: (480, 480),
      },
      VideoQuality.standard: {
        VideoShape.landscape: (832, 480),
        VideoShape.portrait: (480, 832),
        VideoShape.square: (624, 624),
      },
    },
    steps: {VideoQuality.draft: 12, VideoQuality.standard: 20},
    cfgScale: 6,
    flowShift: 3,
    negativePrompt: _wanNegative,
    minRamBytes: 8 * _gb,
    minGpuBytes: 4 * _gb,
    goodGpuBytes: 6 * _gb,
    note: 'On an RTX 4060 laptop: about 3 minutes for 2 seconds at 832×480.',
  );

  static const wan22 = VideoModel(
    id: 'wan22-ti2v-5b',
    name: 'Wan 2.2',
    maker: 'Wan (Alibaba)',
    summary: 'Text or picture to video up to 720p, and continuing clips. Better motion and detail.',
    family: ModelFamily.wan,
    modes: {VideoMode.text, VideoMode.picture, VideoMode.extend},
    licenses: [ModelLicense.apache2, ModelLicense.mit],
    diffusion: ModelFiles.wan22Ti2v5bQ4,
    textEncoder: ModelFiles.umt5Q4,
    vae: ModelFiles.wan22Vae,
    tinyVae: ModelFiles.taew22,
    fps: 24,
    frameStep: 4,
    maxSeconds: 5,
    sizes: {
      VideoQuality.draft: {
        VideoShape.landscape: (832, 480),
        VideoShape.portrait: (480, 832),
        VideoShape.square: (640, 640),
      },
      VideoQuality.standard: {
        VideoShape.landscape: (960, 544),
        VideoShape.portrait: (544, 960),
        VideoShape.square: (736, 736),
      },
      VideoQuality.high: {
        VideoShape.landscape: (1280, 704),
        VideoShape.portrait: (704, 1280),
        VideoShape.square: (960, 960),
      },
    },
    steps: {VideoQuality.draft: 15, VideoQuality.standard: 20, VideoQuality.high: 20},
    cfgScale: 6,
    flowShift: 3,
    negativePrompt: _wanNegative,
    minRamBytes: 16 * _gb,
    minGpuBytes: 6 * _gb,
    goodGpuBytes: 12 * _gb,
    note: 'On an RTX 4060 laptop (8 GB): about 6 minutes for 2 seconds at 1280×704.',
  );

  static const ltx23 = VideoModel(
    id: 'ltx23-22b',
    name: 'LTX-2.3 with sound',
    maker: 'Lightricks',
    summary: 'Video with matching sound, from text or a picture. Large: needs a strong computer.',
    family: ModelFamily.ltx,
    modes: {VideoMode.text, VideoMode.picture, VideoMode.extend},
    licenses: [ModelLicense.ltx2, ModelLicense.gemma],
    diffusion: ModelFiles.ltx23Q4,
    llm: ModelFiles.gemma3_12bQat,
    connectors: ModelFiles.ltx23Connectors,
    vae: ModelFiles.ltx23VideoVae,
    audioVae: ModelFiles.ltx23AudioVae,
    fps: 24,
    frameStep: 8,
    maxSeconds: 5,
    sizes: {
      VideoQuality.draft: {
        VideoShape.landscape: (768, 416),
        VideoShape.portrait: (416, 768),
        VideoShape.square: (576, 576),
      },
      VideoQuality.standard: {
        VideoShape.landscape: (960, 544),
        VideoShape.portrait: (544, 960),
        VideoShape.square: (736, 736),
      },
      VideoQuality.high: {
        VideoShape.landscape: (1280, 736),
        VideoShape.portrait: (736, 1280),
        VideoShape.square: (960, 960),
      },
    },
    steps: {VideoQuality.draft: 15, VideoQuality.standard: 20, VideoQuality.high: 20},
    cfgScale: 6,
    negativePrompt: 'worst quality, low quality, blurry, distorted, artifacts',
    minRamBytes: 32 * _gb,
    minGpuBytes: 8 * _gb,
    goodGpuBytes: 24 * _gb,
    experimental: true,
    note: 'Not yet tried with this app. Expect long waits on graphics cards under 24 GB.',
  );

  static const models = <VideoModel>[wan21Small, wan22, ltx23];

  static VideoModel? byId(String id) => models.where((m) => m.id == id).firstOrNull;
}
