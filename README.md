<p align="center">
  <img src="Assets/banner.svg" alt="A full moon over layered waves at night" width="100%" />
</p>

<h1 align="center">Hush</h1>

<p align="center">
  <a href="https://apps.apple.com/us/app/hush-focus-sounds/id6761935532">
    <img src="https://img.shields.io/badge/App_Store-Download-blue?style=for-the-badge&logo=apple&logoColor=white" alt="App Store" />
  </a>
  <a href="https://github.com/abdeen-labs/hush/actions/workflows/tests.yml">
    <img src="https://img.shields.io/github/actions/workflow/status/abdeen-labs/hush/tests.yml?style=for-the-badge&label=Tests" alt="Tests" />
  </a>
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-GPL--3.0-green?style=for-the-badge" alt="License" />
  </a>
  <img src="https://img.shields.io/badge/Platform-iOS_18+_|_macOS_26.5+-lightgrey?style=for-the-badge&logo=apple" alt="Platform" />
  <img src="https://img.shields.io/badge/Swift-6-orange?style=for-the-badge&logo=swift&logoColor=white" alt="Swift" />
</p>

<p align="center">
  Focus sounds you shape yourself, for iPhone, iPad and Mac.
</p>

---

Mix up to six sounds, and Hush paints them: rain falls, fire throws sparks, and the moon rises over the water when you press play. Set a timer and the moon goes down with it.

### On iPhone, iPad and Mac
One app, three shapes. The Mac app has its own window, a sound library, menus and shortcuts, and a panel in the menu bar. On iPhone the timer shows on the Lock Screen and in the Dynamic Island.

### 90+ Recordings
Rain, thunder, fire, ocean, birds, cafes, trains and more, by category. Import your own, too.

### Made Live
White, pink, brown, gray and green noise. Rainfall, surf, gusts, a fan, an airplane cabin, singing bowls and wind chimes. All synthesized on the device as you listen, so they never loop, and each texture has a control to shape it.

### Brain Sounds
Binaural, isochronic and monaural beats from Delta to Gamma, steady tones from 174 to 963 Hz, a drone, a deep hum and a glass pad.

### Speech Masking
Noise shaped like speech, with adjustable strength, for noisy rooms.

### Motion and Drift
Send a sound swaying from side to side or orbiting around you. Turn on Drift and every level wanders slowly.

### Scenes
Sixteen to start with. Edit them, save your own, put them in order, and share one as a link that carries the whole mix.

`Focus` `Deep Work` `Sleep` `Calm` `Storm` `Speech Mask` `Pulse` `Coffee Shop` `Rainy Day` `Forest` `Cozy` `Night Flight` `Lagoon` `Temple Rain` `Lake House` `Road Trip`

### Siri, Shortcuts, and Spotlight
Play a scene, start a timer, pause, or stop with Siri or Shortcuts. You can also search for scenes directly in Spotlight.

---

### Privacy

No accounts. No analytics. No tracking. Your sounds, your device, your business.

---

## Building

Open `hush.xcodeproj` in Xcode 27 or later and build the `hush` scheme for iOS 18+ or macOS 26.5+. The first build may ask for the Metal toolchain: `xcodebuild -downloadComponent MetalToolchain`.

## License

Hush is licensed under the [GNU General Public License v3.0](LICENSE).

## Acknowledgments

- Most ambient sounds are from [Moodist](https://moodist.mvze.net) ([GitHub](https://github.com/remvze/moodist)) by [@remvze](https://github.com/remvze), which is MIT-licensed and includes some sounds under the two licenses below
- The other sounds are licensed under:
  - [Pixabay Content License](https://pixabay.com/service/license-summary/)
  - [CC0 (Creative Commons Zero)](https://creativecommons.org/publicdomain/zero/1.0/)

The launch animation on iPhone and iPad plays with [Lottie](https://github.com/airbnb/lottie-ios) by Airbnb, under the Apache License 2.0.

See [LICENSE-THIRD-PARTY.txt](hush/Resources/LICENSE-THIRD-PARTY.txt) for full license texts.
