import Foundation

final class TouchBarLyricState {
    private let lock = NSLock()
    private var text: String?
    private var revision = 0

    func set(_ newText: String?) {
        let normalized = newText?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let value = (normalized?.isEmpty ?? true) ? nil : normalized
        lock.lock()
        if value != text {
            text = value
            revision += 1
        }
        lock.unlock()
    }

    func snapshot() -> (text: String?, revision: Int) {
        lock.lock()
        let result = (text, revision)
        lock.unlock()
        return result
    }
}

@MainActor
final class TouchBarLyricsCoordinator {
    private let state: TouchBarLyricState
    private let service = NowPlayingService()
    private var clockTimer: Timer?
    private var randomColorTimer: Timer?
    private var snapshot: NowPlayingSnapshot?
    private var snapshotDate = Date()
    private var lyrics: [LyricLine] = []
    private var lyricsIdentity: String?
    private var lyricsEnabled = false
    private var lastText: String?
    private var themeIdentity: String?
    private var themeHasArtwork = false
    private var placeholderThemeActive = false
    private var backgroundMode: BackgroundMode = .cover
    private var randomThemeIdentity: String?

    var onThemeChange: ((ArtworkTheme) -> Void)?

    init(state: TouchBarLyricState) {
        self.state = state
    }

    func start() {
        guard clockTimer == nil else { return }
        service.onSnapshot = { [weak self] snapshot in
            self?.consume(snapshot)
        }
        service.onLyrics = { [weak self] identity, lines in
            guard let self, self.lyricsIdentity == identity else { return }
            self.lyrics = lines
            self.updateCurrentLine()
        }
        service.start()
    }

    func setLyricsEnabled(_ enabled: Bool) {
        lyricsEnabled = enabled
        if enabled {
            startLyricClock()
            updateCurrentLine()
        } else {
            clockTimer?.invalidate()
            clockTimer = nil
            lastText = nil
            state.set(nil)
        }
    }

    func perform(_ command: NowPlayingControlCommand) {
        service.perform(command)
    }

    func setBackgroundMode(_ mode: BackgroundMode) {
        backgroundMode = mode
        placeholderThemeActive = false
        randomThemeIdentity = nil
        themeIdentity = nil
        themeHasArtwork = false
        updateTheme(with: snapshot)
    }

    private func startLyricClock() {
        guard clockTimer == nil else { return }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateCurrentLine()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        clockTimer = timer
    }

    private func consume(_ newSnapshot: NowPlayingSnapshot?) {
        snapshot = newSnapshot
        snapshotDate = Date()
        updateTheme(with: newSnapshot)
        guard let newSnapshot else {
            lyrics = []
            lyricsIdentity = nil
            state.set(nil)
            return
        }
        if lyricsIdentity != newSnapshot.identity {
            lyricsIdentity = newSnapshot.identity
            lyrics = []
        }
        updateCurrentLine()
    }

    private func updateCurrentLine() {
        guard lyricsEnabled, let snapshot else {
            state.set(nil)
            return
        }
        guard !lyrics.isEmpty else {
            state.set(nil)
            return
        }
        let elapsed: TimeInterval
        if snapshot.playbackRate > 0.01 {
            elapsed = snapshot.elapsed
                + Date().timeIntervalSince(snapshotDate) * snapshot.playbackRate
        } else {
            elapsed = snapshot.elapsed
        }

        var currentText: String?
        for line in lyrics {
            if line.time <= elapsed + 0.12 {
                currentText = line.text
            } else {
                break
            }
        }
        if currentText == nil {
            currentText = lyrics.first?.text
        }
        if currentText != lastText {
            lastText = currentText
            state.set(currentText)
        }
    }

    private func updateTheme(with snapshot: NowPlayingSnapshot?) {
        if backgroundMode == .random {
            let identity = snapshot?.identity
            if !placeholderThemeActive || randomThemeIdentity != identity {
                placeholderThemeActive = true
                randomThemeIdentity = identity
                themeIdentity = identity
                themeHasArtwork = false
                onThemeChange?(.random())
            }
            startRandomColorTimer()
            return
        }

        randomThemeIdentity = nil
        guard let snapshot else {
            themeIdentity = nil
            themeHasArtwork = false
            if !placeholderThemeActive {
                placeholderThemeActive = true
                onThemeChange?(.random())
            }
            startRandomColorTimer()
            return
        }

        placeholderThemeActive = false
        if themeIdentity != snapshot.identity {
            themeIdentity = snapshot.identity
            themeHasArtwork = false
            if let artwork = snapshot.artwork {
                themeHasArtwork = true
                placeholderThemeActive = false
                stopRandomColorTimer()
                onThemeChange?(.extract(from: artwork))
            } else {
                placeholderThemeActive = true
                onThemeChange?(.random())
                startRandomColorTimer()
            }
        } else if let artwork = snapshot.artwork, !themeHasArtwork {
            themeHasArtwork = true
            placeholderThemeActive = false
            stopRandomColorTimer()
            onThemeChange?(.extract(from: artwork))
        } else if snapshot.artwork == nil, !themeHasArtwork {
            placeholderThemeActive = true
            startRandomColorTimer()
        }
    }

    private func startRandomColorTimer() {
        guard randomColorTimer == nil else { return }
        let timer = Timer(timeInterval: 6.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.placeholderThemeActive else { return }
                self.onThemeChange?(.random())
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        randomColorTimer = timer
    }

    private func stopRandomColorTimer() {
        randomColorTimer?.invalidate()
        randomColorTimer = nil
    }
}
