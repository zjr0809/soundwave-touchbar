# Compatibility

## Architectures

`scripts/build_app.sh` creates a universal binary containing `arm64` and `x86_64`.

## macOS

- Minimum deployment target: macOS 13 Ventura.
- macOS 14.2 and later: Core Audio system-output Process Tap.
- macOS 13–14.1: ScreenCaptureKit audio-only fallback with microphone capture disabled.
- Global Touch Bar presentation uses the system-modal `NSTouchBar` interfaces available since macOS 10.14.

## Touch Bar hardware

The renderer has no fixed-resolution framebuffer and uses Auto Layout constraints, so it adapts to the available Touch Bar width. The private DFR and CoreBrightness controllers discover device identifiers at runtime instead of hardcoding one Mac model.

Supported Touch Bar generations when running macOS 13 or later:

- 2017–2019 13-inch and 15-inch MacBook Pro
- 2019 16-inch MacBook Pro
- 2020 13-inch MacBook Pro, Intel and M1
- 2022 13-inch MacBook Pro with M2

The 2016 Touch Bar MacBook Pro is limited to macOS 12 by Apple. Native system-output capture APIs used by this project require later macOS versions, so 2016 hardware is not supported without a third-party virtual audio device, which this project intentionally does not require.

## Display and input

- Window preview works on Macs without Touch Bar.
- Fullscreen mode works on any supported display.
- Physical Touch Bar Controls and brightness restore when the app exits normally.
- Force-quitting the app can leave system presentation preferences unchanged until the next normal launch or manual system adjustment.

## Supported media player

- Apple Music: full support for playback controls, metadata, artwork, and synchronized lyrics.
- Other players: system audio visualization remains available; media controls and synchronized lyrics are best-effort and may not work.

## App distribution

The project uses private frameworks and is suitable for local/ad-hoc distribution. It cannot be submitted to the Mac App Store.
