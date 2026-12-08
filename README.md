# Just Video Editor

A video editor for Android, Windows, macOS, Linux and the web, built with Flutter from one codebase. It does multi-track editing, colour grading, text and sound, and on-device AI tools. In beta, it also makes video with open AI models that run on your own computer.

The editing model, preview and export live in [just_video_engine](https://github.com/just-unknown-dev/just-video-engine), published on pub.dev. This repository is the app built on it.

---

## Download

Builds for Android (APK) and Windows (zip) are on the [Releases](https://github.com/just-unknown-dev/just-video-editor/releases) page.

- **Android**: download the APK and open it. Your phone may ask you to allow installs from your browser or file manager first.
- **Windows**: unzip and run `just_video_editor.exe`. The zip includes FFmpeg (LGPL), so nothing else is needed. Windows SmartScreen may warn about an unrecognised app the first time; choose **More info**, then **Run anyway**.

---

## Features

- **Timeline**: multi-track editing with move, trim, split, ripple, roll, slip and slide, snapping, multi-select, copy and paste, markers, and undo and redo. Projects save as you work and come back after a crash.
- **Clips**: speed and speed ramps that keep the pitch, reverse, freeze frame, detach audio, crop, rotate and flip, and picture in picture. Transform, opacity, volume and every effect setting take keyframes with easing, edited on a graph.
- **Transitions**: dissolve, dip to black, push, zoom and spin.
- **Colour and compositing**: 12 built-in looks, `.cube` LUT import, colour wheels, curves and HSL, chroma and luma keys, feathered shape masks, blend modes, adjustment layers, blur, sharpen, vignette and grain. HDR (HLG and PQ) video is edited as HDR.
- **Text and stickers**: text with fonts, outline, shadow, background and animations (fade, slide, pop, zoom, spin, typewriter), emoji and shape stickers.
- **Sound**: built-in music beds and sound effects, voice-over recording, waveforms, fades, volume keyframes, auto-ducking, beat markers, and voice effects: noise reduction, pitch, bass, treble, reverb, echo, robot and telephone.
- **On-device AI**: auto captions, text to speech, background removal, auto reframe, motion tracking, scene detection and silence removal. Nothing is uploaded and no model ships with the app; each platform offers what its own system provides (see [Platforms](#platforms)). Results are ordinary edits you can undo.
- **AI video (beta)**: video from a description, from a picture, or continuing a clip, with open models (Wan 2.1, Wan 2.2, LTX-2.3) that you choose to download. A device check says which ones your computer can run. Downloads resume after an interruption and are checked against their SHA-256.
- **Export**: MP4 (H.264 or HEVC, 10-bit HDR where the device can encode it) or GIF, with presets for Reels, TikTok and Shorts, YouTube 1080p, 4K and small files. On Android an export carries on in the background.
- **Projects**: templates with media slots, project bundles (`.jvp`) that carry a project and all its media to another device, and editing proxies that keep large videos smooth.
- **Interface**: a touch layout on phones. On tablets, desktops and the web, workspaces for Edit, Colour, Audio, Effects and Captions, with resizable panels and Source and Program monitors. Dark and light themes, and keyboard shortcuts you can rebind.

---

## Platforms

| Platform | Status |
|---|---|
| Android 7.0 (API 24) and later | Everything above except generating video: the AI video models page and its device check are there, and generation comes in a later update. |
| Windows | Editing, preview and export through FFmpeg. Captions and text to speech use Windows speech. AI video works here. Background removal and auto reframe are Android-only for now. Checked on Windows 11. |
| macOS and Linux | The same desktop engine as Windows, written but not yet run. |
| Web | Editing, preview and export in the browser with WebCodecs. Captions only where the browser recognises speech on the device. No background removal, text to speech or AI video. Checked in Chrome; Safari and Firefox are untested. |
| iOS | Not supported yet. The app opens, but it cannot preview or export. |

---

## Getting started

You need Flutter 3.50 or later (Dart 3.14).

```sh
git clone https://github.com/just-unknown-dev/just-video-editor.git
cd just-video-editor
```

The app uses [just_downloader](https://github.com/just-unknown-dev/just-downloader), which is not on pub.dev yet. Clone it into `packages/`:

```sh
git clone https://github.com/just-unknown-dev/just-downloader.git packages/just_downloader
```

Then point the app at it with a `pubspec_overrides.yaml` in the repository root. Git ignores this file, so it stays on your machine:

```yaml
dependency_overrides:
  just_downloader:
    path: packages/just_downloader
```

Now fetch the packages and run:

```sh
flutter pub get
flutter run -d windows    # or android, macos, linux, chrome
```

To work on just_video_engine next to the app, clone it into `packages/just_video_engine` and add it to the same `dependency_overrides`.

### Windows, macOS and Linux: FFmpeg

The desktop engine loads the shared libraries of FFmpeg 6, 7 or 8 at run time. The Windows download on the Releases page includes them; a build from source does not. Put them next to the built executable or in an `ffmpeg/` folder beside it, or set `JVE_FFMPEG_DIR` to their folder. During development the engine also finds FFmpeg from Homebrew on macOS, from the system on Linux, and from a Blender install on Windows. Without FFmpeg the app still opens and edits, but cannot preview or export.

The [engine's README](https://github.com/just-unknown-dev/just-video-engine#windows-macos-and-linux) lists the file names, the search order, and the licence you take on when you ship FFmpeg.

### Web

The browser needs WebCodecs and the Origin Private File System, as in current Chrome and Edge.

### AI video

No setup is needed. Open **AI video models** from the home screen: it checks what the computer can run, then downloads the generation runtime and the models you pick, after you accept each model's licence. A Hugging Face token is optional and is only sent to huggingface.co.

---

## Development

```sh
flutter analyze
flutter test
dart format .             # line width 120, set in analysis_options.yaml
```

The built-in assets come from scripts in `tool/`, run with Python 3 from the repository root:

| Script | Makes |
|---|---|
| `generate_icons.py` | Every platform's app icon and the Android splash, from `assets/branding/logo.png` (needs Pillow) |
| `generate_luts.py` | The 12 looks in `assets/luts/` |
| `generate_sounds.py` | The music beds and sound effects in `assets/music/` and `assets/sfx/`, synthesised so they carry no third-party licence |

### Layout

```
lib/
  app/              start-up, services (just_di), theme
  data/             project library, project bundles, settings
  media/            thumbnail, waveform and proxy caches, looks, sounds
  ai/               AI video: model catalog, device check, downloads
  features/
    library/        home screen: projects, templates, canvas presets
    editor/         timeline, monitors, panels, toolbars, workspaces
    export/         export presets and progress
    ai/             AI video models page
  widgets/          shared widgets
assets/             looks, music, sound effects, branding, Inter font
tool/               asset scripts
docs/               ARCHITECTURE.md
```

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) covers the design in depth: the layers, each platform's engine, the colour pipeline and how every feature works. [CHANGELOG.md](CHANGELOG.md) lists what each version changed.

### Packages

Besides the two above, the app is built on our other `just_*` packages from pub.dev: [just_signals](https://pub.dev/packages/just_signals) for editor state, [just_di](https://pub.dev/packages/just_di) for services, [just_database](https://pub.dev/packages/just_database) for the project library, [just_storage](https://pub.dev/packages/just_storage) for settings, [just_colours](https://pub.dev/packages/just_colours) for colour pickers, [just_inputs](https://pub.dev/packages/just_inputs) for shortcuts, [just_audio_engine](https://pub.dev/packages/just_audio_engine) for previewing sounds and [just_deflate](https://pub.dev/packages/just_deflate) for project bundles.

---

## Third-party content

- The [Inter](https://rsms.me/inter/) font is bundled under the SIL Open Font License (`assets/fonts/OFL.txt`).
- The Windows download includes the FFmpeg 8.1 libraries, an LGPL v3 build from [FFmpeg-Builds](https://github.com/FFmpeg-Builds/FFmpeg-Builds), unchanged. Their licence is in `ffmpeg/LICENSE.txt` inside the zip, and the source is at [ffmpeg.org](https://ffmpeg.org/download.html).
- The AI video models are not part of the app. Each has its own licence (Apache 2.0 for Wan; the LTX-2 Community License for LTX-2.3), shown and accepted before its first download.
