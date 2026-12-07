# Just Video Editor — Architecture & Roadmap

## Decisions (agreed)

| Topic | Decision |
|---|---|
| Platforms | Android first, then Desktop (Windows/macOS/Linux), then Web. iOS folder kept but out of scope. |
| Engine | Pure-Dart editing core (part of `just_video_engine`, its own repository, published on pub.dev) shared by every platform, behind a `VideoEngine` interface. Android engine on **Jetpack Media3 1.11** (`CompositionPlayer` preview, `Transformer` export, GPU `GlEffect`s, hardware codecs). Desktop on FFmpeg over FFI with a Flutter (GPU shader) compositor; Web on WebCodecs with the same compositor. |
| UX | Adaptive: a touch layout on phones; Premiere Pro-style workspaces (Edit, Colour, Audio, Effects, Captions) with resizable panels and Source/Program monitors on tablets, desktops and the web; same project format. |
| Look | Brand from the logo: coral `#F5746F` as the one accent on neutral greys; dark and light themes (follows the system, switchable); Inter (bundled, OFL) with tabular digits for timecodes. |
| v1 scope | Core timeline, text/stickers/audio, color/compositing, AI tools — delivered in the phases below. |
| AI | On-device first (MediaPipe / ML Kit / whisper.cpp / ONNX Runtime). No cloud dependency. |
| Own packages | `just_*` packages from pub.dev wherever they fit (see below). |

## Layers

```
┌──────────────────────────────────────────────────────────────────┐
│ App (lib/)                                                       │
│  features/library   project list, create/open/delete            │
│  features/editor    preview, timeline, inspector, toolbars       │
│                     phone layout  |  panel layout (≥ 900 dp)     │
│  features/export    presets, progress                            │
│  app/               DI (just_di), theme, routing, settings       │
└───────────────┬──────────────────────────────────────────────────┘
                │ EditorController (just_signals: project, playhead,
                │ selection, zoom …) applies EditCommands via History
┌───────────────▼──────────────────────────────────────────────────┐
│ just_video_engine (pub.dev): lib/src/core (pure Dart, no Flutter)│
│  model/    Project, MediaAsset, Track, Clip, Keyframes, Effects  │
│  edit/     EditCommand ops: insert, move, trim, split, ripple …  │
│  history/  undo/redo with coalescing                             │
│  render/   RenderPlan compiler: Project → engine-neutral plan    │
│  io/       versioned JSON + migrations                           │
└───────────────┬──────────────────────────────────────────────────┘
                │ RenderPlan (JSON)
┌───────────────▼──────────────────────────────────────────────────┐
│ just_video_engine (pub.dev): backends  (Flutter plugin)          │
│  Dart: VideoEngine, PreviewSession, ExportJob, MediaProbe        │
│  android/ Kotlin: Media3 CompositionPlayer → SurfaceProducer      │
│           texture, Transformer export, LayerCompositorEffect     │
│           (GLSL compositor), thumbnails, waveforms, tools        │
│  desktop: FFmpeg over FFI + Flutter shader compositor            │
│  web: WebCodecs + media elements + Flutter shader compositor     │
│       + Dart MP4 muxer, media in the origin private file system  │
└──────────────────────────────────────────────────────────────────┘
```

### Key rules

- **Time** is integer microseconds everywhere (matches Media3). Frame rates are rationals; snapping to frames happens in the core.
- **Model is immutable.** Every edit is an `EditCommand` that maps `Project → Project`; `History` stores snapshots, so undo/redo is exact and cheap (structural sharing).
- **The engine backends never see the editing model.** The core compiles the project into a `RenderPlan` (layers → sequences of segments with gaps, per-segment effects, keyframed transforms, audio mix). Each engine backend only has to render a plan, which keeps Android/Desktop/Web interchangeable.
- **Preview = export.** The same plan drives `CompositionPlayer` and `Transformer`, so what you see is what you export.
- Platform calls go through a typed method/event channel API in `just_video_engine` (Android), or straight to the desktop/web engines in Dart; platforms without a backend (or a desktop without FFmpeg) get `UnsupportedVideoEngine` so the UI still runs.

### Android engine

Media3 plays only the **bottom video layer** as one sequence (gaps are
transparent stills); every other visual layer is drawn by our composition-level
`LayerCompositorEffect`, which receives that layer as its input texture and
decodes overlays itself (`VideoFrameSource`: MediaCodec → SurfaceTexture).
Sound from all layers is mixed through extra audio-only sequences. One video
input keeps seeking and paused previews reliable; preview and export run the
same effect.

- **Live edits** (transforms, crop, effects, masks, blend modes) swap the plan
  in a `PlanHolder`; while paused the frame is re-rendered by seeking 1 ms away
  and back (ExoPlayer ignores a seek to its current position).
- **Variable-frame-rate media**: while paused, layers are evaluated at the
  playhead (`stillTimeUs`), not at the delivered frame's timestamp.
- **Shader variants** (external/2D × plain/full grade × blend) are compiled on
  demand. The sampler type is spliced into the source instead of chosen with
  `#ifdef`: the emulator's GL layer scans raw source for the external-sampler
  keyword and would otherwise treat 2D samplers as external.

### Colour pipeline (reference for every engine)

Per layer, on straight (un-premultiplied) colour:

1. sample (and **sharpen** with 4 neighbour taps)
2. to working space (SDR: as-is; HDR: HLG signal with graphics white at 0.75)
3. **keys** — chroma (Cb/Cr distance with smoothness and spill desaturation) or luma
4. **exposure** (in ~linear light)
5. affine adjustments folded into one 3×4 matrix: brightness, contrast,
   saturation, hue, lightness, temperature, tint, fade, mono, sepia, invert
6. **levels** (whites/blacks), **highlights/shadows**, **vibrance**
7. **lift/gamma/gain** wheels: `pow(gain·(c + lift·(1−c)), 1/gamma)`
8. **HSL**: 8 hue bands with partition-of-unity tent weights
9. **curves**: master then per channel, monotone cubic through 5 points
10. **LUT** (`.cube`, trilinear, mixed by intensity)
11. **vignette** and **grain**
12. mask × opacity → alpha; **blend mode** (W3C formulas) against a copy of the
    output; back to output space; premultiplied out.

Adjustment layers apply steps 1–12 to a copy of everything drawn beneath them.
The GLSL lives in `gl/Shaders.kt`; `color.curves` and `.cube` parsing are also
implemented in pure Dart (`just_video_engine`, `lib/src/core/color`) for previews and tests.

### Use of `just_*` packages

| Package | Used for |
|---|---|
| `just_signals` | Editor state (project, playhead, selection, zoom), fine-grained rebuilds of timeline/preview |
| `just_di` | Service registration (engine, repositories, settings) and test overrides |
| `just_database` | Project library + media index (works on web via OPFS/IndexedDB) |
| `just_storage` | App settings, export presets, UI preferences |
| `just_colours` | Colour pickers, palettes and gradients (text, backgrounds, grading) |
| `just_inputs` | Rebindable keyboard shortcuts on desktop/web (J/K/L, S split, etc.) |
| `just_dart` | Transform/tracking math where `vector_math` is not enough |
| `just_audio_engine` | Previewing music/SFX library items outside the timeline |
| `just_deflate` | Project bundle export/import (`.jvp`, zipped project + media) |
| `just_graphics_engine` | Later: 3D titles / glTF overlays (Android/iOS only — flutter_gpu) |

## Roadmap

Each phase ends with something usable on Android.

**Phase 0 — Foundation** *(done)*
Workspace, core model, edit commands, undo/redo, versioned project JSON, RenderPlan compiler, engine plugin with Media3: media probe, thumbnails, real-time multi-track preview into a Flutter texture, MP4 export with progress. Adaptive editor shell: project library, media import, preview, multi-track timeline (move, trim, split, delete, zoom, snapping), export screen.

**Phase 1 — Core editing** *(done)*
Speed (constant + curve ramps with pitch keep), keyframes for transform/opacity/volume with easing, transitions (dissolve, wipe, slide, zoom, blur), picture-in-picture/overlay tracks, crop/rotate/flip/canvas fit, freeze frame, reverse, detach audio, fades, markers, ripple/roll/slip/slide tools, multi-select, copy/paste, autosave + crash recovery.

**Phase 2 — Text, stickers & audio** *(done; GIF/Lottie stickers and a compressor later)*
Text layers (fonts, stroke, shadow, background, per-character animations, templates), stickers (GIF/WebP/Lottie), music & SFX library, voice-over recording, waveforms, volume keyframes, auto-ducking, beat markers, audio effects (EQ, compressor, reverb, pitch).

**Phase 3 — Colour & compositing** *(done; 10-bit HDR export needs a device with HDR encoding to verify)*
Filters, LUTs (`.cube`), colour wheels / curves / HSL, chroma key, shape & feathered masks, blend modes, adjustment layers, blur/sharpen/vignette/grain, HDR (HLG/PQ) editing with tone-mapping and 10-bit export.

**Phase 4 — AI (on-device)** *(done on Android)*
No model files are bundled with the app: these features use what the platform
provides on the device, and classic signal processing where that is enough.
The one exception is video generation (below), whose open models the user
chooses to download. Each analysis runs as an engine job with progress and
cancel, and its result becomes ordinary undoable edits.

| Feature | How |
|---|---|
| Auto-captions | Android `SpeechRecognizer` fed decoded 16 kHz PCM through a pipe (Android 13+), phrase by phrase from energy-based voice detection. On-device recogniser first, then the default recogniser offline, then online (the user is told), and the offline language pack is requested for next time. Captions become text clips on a Captions track. |
| Text-to-speech | Android `TextToSpeech` into WAV, added as an audio clip (also "Read aloud" for text clips). |
| Background removal | ML Kit subject segmentation (model delivered by Google Play services) per sampled frame → a compressed matte file → `key.matte` effect sampled by the compositor. |
| Auto-reframe | ML Kit face detection → smoothed subject path → fill + offset keyframes that never uncover the canvas. |
| Motion tracking | Normalised cross-correlation template tracker on low-res luma; the overlay gets x/y keyframes. |
| Scene detection | Luma histogram + layout distance with an adaptive threshold → split points. |
| Silence removal | Waveform peaks below a threshold → `CutRanges` (split + ripple delete). |
| Noise reduction | `audio.denoise`: STFT spectral gating with a minimum-statistics noise floor (real-time Media3 audio processor). |
| Beat detection | Onset detection on waveform peaks (Phase 2). |

Captions use each platform's on-device recogniser (Android, Windows, and
browsers that recognise speech locally); whisper.cpp and segmentation models
would need opt-in model downloads and are left for later.

**AI video generation (opt-in downloads)** *(desktop; Android shows the models and device check, generation later)*
Video from text, from a picture, or continuing a clip, with open-weight models
running on the device through [stable-diffusion.cpp](https://github.com/leejet/stable-diffusion.cpp).

| Part | How |
|---|---|
| Catalog | `lib/ai/model_catalog.dart`, built into the app: Wan 2.1 T2V 1.3B, Wan 2.2 TI2V 5B (Apache 2.0) and LTX-2.3 22B with sound (LTX-2 Community License, Gemma text encoder; marked experimental). Every file is pinned to a revision with its size and SHA-256. Shared files (the UMT5 text encoder) download once. Runtime builds are pinned release archives: Vulkan (default), CUDA for NVIDIA cards (optional, ~1 GB), Linux Vulkan, macOS Metal. |
| Downloads | `ModelStore` (`lib/ai/model_store.dart`) over `just_downloader` (its own repository, `packages/just_downloader` through `pubspec_overrides.yaml` until it is on pub.dev). Each file is one download task (`ai-file:<file id>`), so a file several models share is fetched once; files come over parallel ranged connections, resume after an interruption or a restart, are checked against their size and SHA-256, and land in `ai_models/files/<file id>/`. On Android they keep going in the downloader's foreground service when the app is closed. Downloads under way are remembered (`aiDownloads` in just_storage) and picked up when the app starts; a cancelled one is paused, so it resumes later. A free-space check comes first. Runtime archives, once all are in, are stream-inflated (entries larger than memory) into `ai_models/runtimes/<id>/` and deleted. The user accepts each model's licenses before its first download. An optional Hugging Face token (encrypted with just_storage) is given to the downloader for huggingface.co only, kept in memory there, and never sent to the CDNs it redirects to. |
| Device check | `VideoEngine.generationSupport` reports memory, free disk and, once a runtime is installed, the ggml devices with their memory (`sd_list_devices`, `sd_device_memory`). `checkModel` turns that into "runs well / slow here / won't run here" per model from its memory needs ("not checked yet" until a runtime lists the graphics). Sizes are nominal: 90% of a threshold meets it, since a 32 GB computer reports about 31.7 GB and an 8 GB card about 7.8 GB. |
| Runtime loading | `SdRuntime` (engine, desktop): ggml and stable-diffusion.cpp are loaded by full path; the runtime folder goes on `PATH` (CUDA's own DLLs) and `ggml_backend_load_all_from_path` registers the backends once per process. One runtime folder per process: switching needs a restart. The first load (GPU backends initialise) happens on a helper isolate. |
| Generation | `DesktopGenerationJob`: one isolate per job, one job at a time. Options are set by name (`sd_opt_set_*`), the start picture is cover-cropped to the model's size (`init_image`), progress comes through an isolate-local callback (the runtime reports on the calling thread) and is mapped to loading / prompt / steps / decoding / saving. Cancel sets a native flag the callback reads, then asks the runtime to stop on its own thread. Frames (and LTX sound, resampled to 48 kHz stereo) are written to an MP4 with `MediaWriter` in `jve_media/`. The tiny Wan decoders (TAEHV) decode by default: the full decoder is slow on Vulkan, so it is offered with CUDA only. |
| Editor | "AI video" panel (Edit workspace tab, toolbar tool): mode, prompt, model, shape, quality, length. The result is added at the playhead, or right after the clip it continues, with one undoable `AddMedia`. The progress banner shows the step and the time left. |

Measured on an RTX 4060 laptop GPU (8 GB): Wan 2.1 1.3B, 832×480, 2 s: about
3 minutes; Wan 2.2 5B, 1280×704, 2 s: about 6 minutes with the tiny decoder
(the weights stay in system memory and stream to the card). In the app on
the same laptop, at the Draft size: Wan 2.1 1.3B, 640×368, 2 s from text in
about 2 min 20 s; Wan 2.2 continuing that clip, 832×480, 2 s in about
2 min 30 s; the new clip's first frame matches the last one. On a Pixel 8
(Mali, Vulkan) Wan 1.3B ran at about 45 s per step at 320×192, so phones need
the smallest settings; Google Play does not allow downloading native code, so
the Android runtime will ship inside the app.

**Phase 5 — Pro & polish** *(done on Android)*

| Feature | How |
|---|---|
| Export presets | Reels/TikTok/Shorts, YouTube 1080p, 4K (HEVC), small, GIF; any manual change leaves the preset. |
| GIF export | The plan is rendered to MP4, then read back twice (palette by median cut, then frames with Bayer dithering) and LZW-encoded. |
| Background export | A foreground service (`dataSync`/`mediaProcessing`) with a progress notification while any export runs. |
| Constant frame rate | `FrameRateStage` re-times the compositor's output onto the export grid (replaces Media3's frame dropper, which failed mid-sequence) and fills variable-frame-rate gaps. |
| Transition layering | On a magnetic track the incoming clip stays on the base layer; only the outgoing clip's overlap *tail* (source, keyframes and speed ramp sliced) goes to a second layer, so our own decoders only run during transitions. |
| Project bundles (`.jvp`) | A ZIP (written by `ZipWriter`, ZIP64 when needed) with `manifest.json`, `project.json` and every file the project uses — media plus imported LUTs and mattes; URIs become `bundle:<entry>` inside. Media is streamed in stored, JSON deflated with just_deflate. Import unpacks into `jve_media/bundles/<id>/`; unused bundle media is removed when its last project goes. Share sheet (FileProvider) or Downloads. |
| Templates | A template is a project whose visual media clips are slots (`TemplateSlots`). "Use template" asks for media and runs `FillTemplate`, which keeps each slot's timing, effects, keyframes, masks and transitions; shorter video shortens its slot and the main track closes up. Templates travel as bundles too. |
| Proxies | `ProxyLibrary` (per device, never in projects or bundles, so undo cannot lose them): 540p SDR H.264 with a key frame every 0.5 s for videos with a short side above 720. Previews compile with `proxies:`; exports always read originals. |
| Graph keyframe editor | Per property (transform, opacity, volume, every effect parameter): the curve as evaluated, draggable keyframes in time and value, easing per segment, add/remove at the playhead or by double-tap. |
| Shortcuts | Editor commands are just_inputs actions (`EditorInput`), bound by key position; a shortcut fires only with exactly its modifiers held; held keys repeat stepping and zoom. The shortcuts editor rebinds any key (Escape or a second tap cancels) and keeps changes in just_storage. |

Fixed along the way: overlay videos with rotation metadata were turned twice
(the codec rotated its surface output and the compositor rotated again); a
replaced preview player that is slow to release no longer shows an error.

Not verified on a device: keyboard shortcuts with a physical keyboard (the
emulator's injected keys carry no usable key position; the logic is covered by
widget tests).

**Phase 6 — Desktop engine** *(done on Windows; macOS and Linux written, not yet run)*

Windows, macOS and Linux share one Dart engine (`lib/src/desktop`): FFmpeg
over FFI for every decode and encode, and the **Flutter compositor**
(`lib/src/compositor`, shared with the web engine) for every frame.

| Part | How |
|---|---|
| FFmpeg | `FFmpeg` loads libavformat/codec/util/swscale/swresample 6–8 (tested with 8) from `JVE_FFMPEG_DIR`, next to the app (or its `ffmpeg/` folder), Homebrew/system folders, or a Blender install (development). Struct offsets come from FFmpeg's own option tables at load time (AVCodecContext), stable prefixes (AVFormatContext, AVStream, AVFrame, AVPacket) are sanity-checked, and the two AVFrame audio fields without a table are found by decoding a known WAV. Nothing is downloaded: release builds ship an LGPL FFmpeg next to the executable. |
| Decoding | `MediaReader`: frame at a time (last frame at or before it), swscale to RGBA at the needed size with the stream's matrix and range; audio resampled to 48 kHz stereo float with sequential reads; display rotation from the frame's display matrix. The demuxer skips streams no decoder uses (an audio reader never reads video data). It seeks only when the keyframe before the target (from the demuxer's index) lies further ahead than the decoder's frame-thread pipeline, and otherwise decodes on. While playing, a reader that fell behind aims where the clock will be once it has caught up, then holds that frame until the clock gets there; paused and export frames are exact. `keyframeAt` (keyframe-only, one thread) serves thumbnails, and frames while the playhead is dragged far (small steps stay exact; the exact frame follows when the drag ends), with one seek and one picture. Preview decoders open without the rotation probe (the probe info has it). |
| Encoding | `MediaWriter`: x264/x265, then the platform's hardware encoders (Media Foundation, NVENC, QSV, AMF, VideoToolbox), then MPEG-4 Part 2 — whatever the build has; AAC sound; fast-start MP4. |
| Worker | `MediaWorker` isolate: decoders per clip, probes, PNG thumbnails, waveforms, frame capture, proxies, reverse, mattes, export encoding (MP4 and GIF). Requests run one at a time, so previews have a worker of their own and never wait behind background work; thumbnails come from one kept keyframe reader per file. Readers idle for 15 s close, except those of the frame on screen. |
| Compositor | `FrameCompositor` draws each layer's bounding box with one fragment shader (`shaders/layer.frag`, a port of the Android shader: crop, rotation, keys, matte, the whole grade, LUT, curves, mask, blend modes); blend modes and adjustment layers read a snapshot of the frame so far; blur pre-filters the source. Preview and export use the same code. |
| Preview | `FlutterPreviewSession`: frames composited at ≤ 960 px into a `RawImage`; sound from an audio isolate (`waveOut` / ALSA / AudioQueue over FFI) whose played-sample count is the clock. While either monitor plays, the app's `ThumbnailCache` starts no new thumbnails; waveform peaks are saved per file version (`WaveformStore`) so long recordings are read once. |
| Export | Each frame rendered on the GPU, read back and encoded on the worker; sound mixed by `AudioMixer` (speed, ramps, keyframed volume, fades, crossfades and the clip audio effects, ported: EQ shelves, telephone, robot, echo, reverb, denoise, pitch). |
| AI and speech | Scene cuts and motion tracking: the Android algorithms in Dart (`vision.dart`) on their own isolate. Captions on Windows: offline dictation with System.Speech (continuous recognition, absolute timings). Text-to-speech: System.Speech on Windows, `say` on macOS, `espeak-ng` on Linux. Voice-over: `waveIn` / ALSA / AudioQueue. Face reframing and background removal need on-device models and stay Android-only for now (clear message). |
| Files | Native file dialogs (file_selector); exports go to Videos (GIFs to Pictures); "share" shows the file in the file manager. |

Verified on Windows 11 with Blender 5.2's FFmpeg 8: import of a rotated phone
video, thumbnails, preview and playback, text, export (1080p H.264 + AAC in
~1.4× real time), and tests for the codec round trip, compositor (solids,
effects, masks, blend, transitions, adjustment layers, fit, rotation, crop,
flip), mixer and effects, scene cuts, tracking, and speech → captions.

The denoiser (Android and desktop alike) now compensates the bias of its
minimum-statistics noise floor: white noise drops ~9 dB instead of ~5 dB, with
tones untouched.

**Phase 7 — Web engine** *(done; verified in Chrome 152)*

Browsers run `WebVideoEngine` (`lib/src/web`), on the same Flutter compositor
and audio mixer as the desktop engine.

| Part | How |
|---|---|
| Storage | `WebFiles`: imported media, recordings, frames, proxies, reversed clips and exports in the origin private file system as `opfs:<folder>/<name>` URIs (memory `mem:` URIs where OPFS is missing); `data:`, `asset:`, `blob:` and `http(s):` read in place. The app's web-only code (LUT import, proxies, bundles) uses it through `package:just_video_engine/web_files.dart`. |
| Probing | MP4/MOV read by a Dart box parser (`media/mp4.dart`: tracks, codec configs, sample tables, rotation, edit lists); pictures by `createImageBitmap`; anything else by a media element or `decodeAudioData`. |
| Preview frames | One muted media element per visible clip (a few spares are kept): it plays along at the clip's speed while playing and seeks exactly while paused; frames go to Flutter with `createImageFromTextureSource`. Pictures and generated graphics via `createImageBitmap`. |
| Export frames | MP4s decode frame-exactly with WebCodecs (`Mp4FrameReader`: in order, key-frame restarts for jumps, software decoding preferred so held frames never starve a hardware pool); other formats seek a media element. |
| Sound | `WebAudioStore` decodes each file once at 48 kHz (MP4 AAC through ADTS so the video is never loaded whole; priming trimmed by the edit list); `WebPreviewAudio` schedules `AudioMixer` output on a Web Audio clock that leads the video, and the plan's sound is decoded as soon as it changes. |
| Export | Frames composited and read back, encoded with `VideoEncoder` (H.264 High/Main/Baseline at the level the size needs); sound mixed and encoded with `AudioEncoder` (AAC, else Opus); `Mp4Muxer` writes an MP4 with `moov` first (B-frame reordering via composition offsets and an edit list). GIF with the shared encoder. The file is offered as a download. Proxies and reverse re-encode through the same writer. |
| Analysis | Scene cuts and motion tracking: the shared Dart detectors on frames from the decoder. Faces: the Shape Detection API's `FaceDetector` where the browser has it. Captions: Web Speech recognition only when it runs on the device (`processLocally`, sound fed as a track). Background removal and text-to-speech files have no browser API and say so. |
| Recording | `MediaRecorder` (Opus/AAC) with a level meter from an `AnalyserNode`. |
| Files | Pick through a file input (copied into OPFS); export, bundles and "save" become downloads; share uses Web Share with files where available. Project bundles read and write OPFS files in chunks. |

Found and fixed while bringing it up:

- On the web a fragment shader's uniform buffer is used in place, so the
  compositor disposed shaders before the frame was rasterised and every layer
  came out empty. Shaders (and pictures) are now released after rasterising.
- Images handed to Flutter with their source keep it alive until garbage
  collection; decoder frames are copied first so the decoder always gets them
  back (an export otherwise stalled after ~400 frames).
- Codec back-pressure waits on `dequeue` events rather than short timers.
- Panels in the side inspector (AI, captions, speech) closed the editor when
  an action finished: they now close only a sheet or dialog they are in.

Verified in the browser: import, probe (rotated MP4), thumbnails, filmstrips,
preview and playback, grading, scene splitting, reverse (frames checked
against the source), MP4 export (720p30 with AAC, faster than real time,
frames and sound checked), GIF export, project bundle export, and storage
surviving reloads. Not verified: voice-over and captions (no microphone or
local speech model in the test browser), Safari and Firefox.

## Interface (redesign)

| Part | How |
|---|---|
| Brand | `tool/generate_icons.py` builds every platform's icon from `assets/branding/logo.png`: Android legacy, adaptive (foreground inside the safe zone) and monochrome (themed) icons, splash on Android 12+ and earlier, web favicon/icons/maskable icons and manifest, the Windows `.ico`, the macOS icon set, and the icon the Linux runner loads. |
| Theme | `AppPalette` (dark and light) → `buildTheme`; `Palette` reads the active palette for widgets and painters, and `PaletteScope` rebuilds and repaints everything when the theme flips. Coral marks only what is active: playhead, selection, the current tab, the main action, keyframes. |
| Workspaces | `WideEditor` (900 px and wider): a header (projects, logo, name, workspace switcher, undo/redo, More, Export) over `SplitView`s of `EditorPanel`s: Project/Sounds/Stickers (left), Source and Program monitors (centre, side by side when there is room), Effect controls with collapsible sections (right), and the timeline with its tool row and coral timecode. Each workspace has its own panels and remembers its splits (`AppSettings.panelSplits`). Alt+1…5 switch workspaces. |
| Source monitor | `SourceMonitor` plays one media item on its own preview session. Double-click in the Project panel opens it; I/O mark in and out; `,` inserts and `.` overwrites the range at the playhead (`EditSourceRange`: on the magnetic main track an insert splits and pushes clips along, an overwrite replaces the covered span; audio goes to a sound track). |
| Dialogs | `showAdaptivePanel`: landscape screens and wide windows get a centred `PanelDialog`; portrait phones keep bottom sheets. Panels inside the side inspector close nothing but their own sheet (`closeHostSheet`). |
| Library | A home screen: sidebar on wide screens (New project, Import, theme), one-click canvas presets, templates and project cards with hover states. |
| Phones | The touch layout keeps the centred-playhead timeline and bottom tool bar, restyled, with the same transport and timecode as the monitors. |

Verified in the browser (web build): both themes, the workspace layout at 1024×768, the Project panel, the Source monitor (open, mark in/out, insert by button and by key), the inspector sections, the library on desktop and phone sizes, and dialogs vs sheets at 812×375 and 375×812. Windows and Android builds compile; not yet looked at on a device.
