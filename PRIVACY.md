# Privacy

SoundWave TouchBar processes audio locally.

## Audio

- The app does not request microphone permission.
- The app does not create a microphone capture stream.
- System output audio is analyzed in memory and is not recorded, saved, uploaded, or sent to another service.

## Music metadata and artwork

Full playback control, metadata reading, artwork lookup, and synchronized lyrics currently support **Apple Music only**. Apple Music metadata is read locally through macOS Automation. If a track has no embedded artwork, the app may query the public iTunes Search API using the track title and artist.

Lyrics are matched by sending the track title, artist, and query parameters to LRCLIB. Audio and playback progress are not sent.

## Local storage

Appearance settings are stored in `UserDefaults`. Artwork and lyrics use session caches under:

```text
~/Library/Application Support/SoundWaveTouchBar/
```

These caches are removed when the track changes, playback stops, or the app starts a new session.

## Network services

- LRCLIB: lyrics matching
- iTunes Search: fallback artwork lookup

No API keys are required or included in this repository.
