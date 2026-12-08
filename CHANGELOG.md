# Changelog

All notable changes to Just Video Editor are listed here. Versions follow the app's version in `pubspec.yaml`.

## [0.1.0] - Unreleased

The first version.

### Added

- **Home screen**: projects with thumbnails, one-click canvas presets, templates, project import, and the theme switch. On wide screens these sit in a sidebar.
- **Editing**:
  - a multi-track timeline with move, trim, split, ripple, roll, slip and slide, snapping, multi-select, copy and paste, markers, and undo and redo
  - autosave and crash recovery
  - speed with ramps that keep the pitch, reverse, freeze frame, detach audio, crop, rotate, flip and picture in picture
  - transitions: dissolve, dip to black, push, zoom and spin
  - keyframes with easing for transform, opacity, volume and every effect setting, with a graph editor
- **Colour and compositing**: 12 built-in looks, `.cube` LUT import, colour wheels, curves, HSL, chroma and luma keys, feathered masks, blend modes, adjustment layers, blur, sharpen, vignette, grain, and HDR (HLG and PQ) editing.
- **Text, stickers and sound**:
  - text with fonts, outline, shadow, background and animations
  - emoji and shape stickers
  - a built-in music and sound-effect library
  - voice-over, waveforms, fades, auto-ducking and beat markers
  - voice effects: noise reduction, pitch, bass, treble, reverb, echo, robot and telephone
- **On-device AI**: auto captions, text to speech, background removal, auto reframe, motion tracking, scene detection and silence removal. Their results are ordinary edits you can undo.
- **AI video (beta)**: video from a description, from a picture, or continuing a clip, with open models (Wan 2.1, Wan 2.2, LTX-2.3) that run on the computer.
  - The AI video models page checks which models the device can run.
  - It downloads the runtime and the models you pick, after you accept each model's licence. An optional Hugging Face token is supported.
  - Downloads use several connections at once and resume after an interruption or a restart. Each file is checked against its SHA-256.
  - On Android, downloads continue in the background after the app is closed.
- **Export**: MP4 (H.264 or HEVC, 10-bit HDR where the device can encode it) or GIF, with presets for Reels/TikTok/Shorts, YouTube 1080p, 4K and messaging. On Android an export keeps running in the background with a progress notification.
- **Projects**: templates with media slots, project bundles (`.jvp`) that carry a project and its media, and editing proxies for large videos.
- **Interface**:
  - a touch layout on phones
  - on tablets, desktops and the web, workspaces (Edit, Colour, Audio, Effects, Captions) with resizable panels, Source and Program monitors, and Alt+1 to Alt+5 to switch between them
  - the Source monitor marks a range with I and O, then inserts it with `,` or overwrites with `.`
  - panels open as dialogs on wide and landscape screens, and as bottom sheets on portrait phones
  - dark, light and system themes, with coral as the one accent colour
  - keyboard shortcuts that can be rebound
- **Platforms**:
  - Android 7.0 and later, on Jetpack Media3
  - Windows, macOS and Linux, on FFmpeg 6 to 8 loaded at run time
  - the web, on WebCodecs
  - app icons, a splash screen and the "Just Video Editor" name on every platform

### Known limitations

- Generating video works on desktop only. On Android the models page and device check are there; generation comes later.
- On Windows, background removal and auto reframe are not available yet.
- macOS and Linux builds have not been run yet.
- The web version is checked in Chrome only. In the browser, captions need on-device speech recognition, and background removal, text to speech and AI video are not available.
- iOS cannot preview or export yet.
- `just_downloader` is not on pub.dev yet, so building needs a local clone (see the README).
