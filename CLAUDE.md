# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Hush is a focus sounds app for iPhone, iPad and Mac, built with SwiftUI and AVFoundation. It mixes live-synthesized noise, textures, beats and tones with 90+ looping recordings, up to 6 layers at once, and paints the mix as a living sea: the moon rises when it plays and sets as a timer runs out.

## Build & Test

- Xcode 27+, one multiplatform target `hush` (scheme `hush`): **iOS 18+** and native **macOS 26.5+**. `hushWidgets` is an iOS-only widget extension embedded in it.
- The project is folder-synced JSON (`hush.xcodeproj/project.xcproj`): new files join the target by being in the folder. Files `hushWidgets` shares with the app are listed there as membership exceptions.
- Run the tests for **both** platforms; many are gated with `#if os(...)`. CI runs only the iOS tests, because GitHub has too few `xcode-27` machines for both, so run the Mac tests locally.
- Set `HUSH_SILENT=1` (for tests, `TEST_RUNNER_HUSH_SILENT=1`) to mute debug builds. The Mac tests run inside the real app and would otherwise play out loud.
- `TEST_RUNNER_HUSH_RENDER=1` also runs `MacRenderTests`, which attach pictures of the Mac app to the test results.

## Releases

- iOS and macOS ship with the same version and the same build number, so the two apps always match. Both come from the project file; don't override them for one platform.
- `AppStore/LISTING.md` is the one current listing. Edit it in place and never add a copy per version, so there's only ever one to paste from. Then run `check_listing.py`.

## Architecture

### Audio Pipeline

`AudioEngine.shared` owns the `AVAudioEngine` graph. Two playback paths:

1. **Generated sources**: real-time DSP in `AVAudioSourceNode` render callbacks. Each generator conforms to `SoundGenerator` (`generateMono`/`generateStereo`) and lives in `Audio/Generators/`. Textures (rainfall, surf, gusts, fan, cabin, bowls, chimes, green noise, glass pad, deep hum) subclass `TextureGenerator`, which renders in 32-sample blocks and has one `character` control, 0...1.
2. **Recorded sources**: `AVAudioPlayerNode` with a looping `AVAudioPCMBuffer`, then `MotionAudioUnit`, then the mixer. Buffers load on a background queue and are cached in an `NSCache` (200 MB). `SampleLoopPlayer` handles loading and sample-rate conversion.

Audio-thread code is `nonisolated` and must not allocate, lock or retain. Render callbacks reach their objects through `Unmanaged`; objects removed from the graph are parked briefly in `retiredRenderObjects`, because a render cycle may still be using them. Volume fades use `mixerNode.outputVolume`, never the callbacks.

- **Motion** (`LayerMotionProcessor`): sway or orbit per layer. Generated layers run it in their callback, recorded ones in the audio unit, which stays in the chain even when still because rewiring a playing graph clicks.
- **Drift** (`LevelDrift`): slow wandering of each layer's level.
- `AudioOutputMonitor` is the Mac's stand-in for iOS audio session route changes.

### DSP Utilities

`AudioRNG` (xorshift32), `DCBlockingFilter`, `PinkNoiseCore`, `VolumeRamp` (per-buffer gain ramp; the atomic volume is the target, not the applied gain), `StateVariableFilter`, `ResonantBank`, `SlowRandom`, `ToneBank`.

### Data Model

- `SoundType`: generated types, legacy sample types, and `sampleAsset` for registry sounds. `brainSounds` and `liveSounds` are the picker's two generated sections.
- `SoundSource`: one layer (type, volume, tone/beat/masking/character settings, motion, optional asset ID). New fields must be optional, so saved scenes keep decoding, and must be added to `SceneLink` to travel in shared links.
- `SoundAssetRegistry`: bundled recordings, with their symbols in `SoundAssetIcons`. `UserSoundLibrary`: imported ones, IDs prefixed `user.`.
- `Preset`: built-in scenes and saved ones (SwiftData `SavedPreset`). Built-ins can be renamed, hidden, reordered and overridden by an edited copy with the same stable ID.

### App Layer

- `PlayerViewModel` (`@Observable`, main actor): active layers, playback, scenes, timer, session, Now Playing.
- `Seascape/`: `SeascapeState` reads a mix into a mood and weather; `Seascape.metal` draws it from one animatable vector (the field order is shared). `MixSeascape` is the live one, `SceneArt` the still.
- `Views/`: iPhone and iPad screens (`Views/Player/` is the home screen), shared controls and `HushTheme`. `Mac/`: the Mac app, around `MacModel` and `MacSceneStore`. Shared components must work on both.
- An iPad can show several windows on the one shared player. What opens in a single window goes in `WindowState`; each window reports its scene phase under its own ID, and `alertWindow` picks the one that shows alerts.
- `Intents/`, `LiveActivity/`, `Sharing/`: Shortcuts, the timer's Live Activity, scene links. Links are `https://hush.abdeen.dev/scene#...` and `hush://scene?...`; anything read from one is untrusted.

- Scenes and the system: `SceneIndexer` keeps Spotlight current, `startScene` donates what's played in the app, and `SiriAudioIntents` adopts Apple's audio schema on OS 27, whose names and shapes are fixed.

### Key Constraints

- `AudioEngine` asserts the main thread for all public API (`assertMainThread`).
- Binaural beats need headphones; the engine pauses and warns when they disconnect. They can't have motion, which would mix the two ears.
- Never remove a `SoundType` case or change its raw value, a `TonePreset`/`BinauralRange` value, an asset ID or a built-in scene's UUID: saved scenes depend on them.
- Never rename an intent or entity type, or change an entity's ID: people's shortcuts depend on them.
- Enhanced Security is on: `ENABLE_ENHANCED_SECURITY` for all targets, plus the `hardened-process` keys in both entitlement files. Packages must build for arm64e too (`WorkspaceSettings.xcsettings`), which leaves them without an Intel slice, so Lottie is linked on iOS only.
- No claims about health, sleep, focus or the brain in anything people read. "Brain Sounds" is only a section name.
- No stylized wordmarks or letter icons; the mark is the moon over waves.
- Every recording needs its source and license in `Resources/LICENSE-THIRD-PARTY.txt`.
