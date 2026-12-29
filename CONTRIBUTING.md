# Contributing to Hush

Thanks for your interest in contributing! Here's everything you need to get started.

## Building

1. Clone the repo
2. Open `hush.xcodeproj` in Xcode 27 or later
3. Build the `hush` scheme for iOS 18+ (simulator or device) or macOS 26.5+

The seascape is a Metal shader. If the build can't find the Metal compiler, run `xcodebuild -downloadComponent MetalToolchain`.

Xcode fetches the one dependency, [Lottie](https://github.com/airbnb/lottie-ios), which plays the launch animation on iPhone and iPad.

Set `HUSH_SILENT=1` in the scheme's environment to run a debug build without making a sound.

## Project Structure

```
hush/
  App/            App entry point
  Audio/          Audio engine, generators, DSP utilities
  Seascape/       The painted sea: shader, palettes, and how a mix becomes one
  Models/         Data models (SoundSource, Preset, imported sounds)
  ViewModels/     PlayerViewModel (central state)
  Views/          iPhone and iPad screens, shared controls, theme
  Mac/            The Mac app: window, menu bar panel, menus, settings
  LiveActivity/   The timer on the Lock Screen and in the Dynamic Island
  Sharing/        Scene links
  Intents/        Shortcuts and Siri
  Launch/         Launch animation (iPhone and iPad)
  Resources/      Bundled sound files
hushWidgets/      Widget extension: Live Activity, Control Center button
hushTests/        Unit tests
```

## Making Changes

- **Audio generators** conform to the `SoundGenerator` protocol and must be real-time safe (no heap allocation, no locks, no syscalls in render callbacks)
- **All AudioEngine public API** asserts main thread
- **Views** follow MVVM — state lives in `PlayerViewModel`
- **Sound assets** must be CC0, CC-BY, or similarly permissive — include license proof in your PR

## Code Style

- Swift 6 strict concurrency
- No third-party dependencies unless absolutely necessary
- Prefer `@ScaledMetric` and `accessibilityLabel` on all interactive elements

## Pull Request Checklist

- [ ] Builds without warnings
- [ ] Tests pass on iOS and macOS
- [ ] New logic has test coverage where practical
- [ ] VoiceOver labels on new interactive elements
- [ ] No claims about health, sleep or the brain in anything people read
- [ ] No new network requests or data collection
- [ ] Sound assets include license documentation

## Reporting Bugs

Open an issue with:
- Device and system version
- Audio output (speaker, headphones, Bluetooth)
- Steps to reproduce
- What happened vs. what you expected

## Sound Requests

Want to add a new sound? Open an issue with:
- Category (rain, nature, urban, etc.)
- Source or recording details
- License (must be CC0, CC-BY, Pixabay, or self-recorded)

## License

By contributing, you agree that your contributions will be licensed under GPL v3.0, and that they can ship in the App Store version of Hush.
