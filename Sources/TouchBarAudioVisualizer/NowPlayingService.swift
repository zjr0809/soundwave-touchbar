import AppKit
import Foundation
import MediaRemoteShim

struct NowPlayingSnapshot {
    let title: String
    let artist: String
    let album: String
    let artwork: NSImage?
    let duration: TimeInterval
    let elapsed: TimeInterval
    let playbackRate: Double

    var identity: String {
        "\(title.lowercased())|\(artist.lowercased())|\(album.lowercased())|\(Int(duration.rounded()))"
    }
}

struct LyricLine: Codable {
    let time: TimeInterval
    let text: String
}

enum ChineseTextSimplifier {
    nonisolated static func convert(_ text: String) -> String {
        let containsChinese = text.unicodeScalars.contains { scalar in
            let value = scalar.value
            return (0x3400...0x9FFF).contains(value)
                || (0xF900...0xFAFF).contains(value)
                || (0x20000...0x2FA1F).contains(value)
        }
        guard containsChinese else { return text }
        let mutable = NSMutableString(string: text)
        CFStringTransform(
            mutable,
            nil,
            "Traditional-Simplified" as CFString,
            false
        )
        return mutable as String
    }
}

enum NowPlayingControlCommand {
    case previous
    case togglePlayPause
    case next
}

@MainActor
final class NowPlayingService {
    private static var didCleanupSessionCaches = false
    var onSnapshot: ((NowPlayingSnapshot?) -> Void)?
    var onLyrics: ((String, [LyricLine]) -> Void)?
    var onMusicAccessDenied: ((Bool) -> Void)?

    private var pollTimer: Timer?
    private var keys: [String: String] = [:]
    private var lyricsTask: Task<Void, Never>?
    private var activeLyricsIdentity: String?
    private var isFetchingLyrics = false
    private var generation = 0
    private var refreshCount = 0
    private var artworkIdentity: String?
    private var cachedArtwork: NSImage?
    private var artworkFetchInFlight = false
    private var artworkRetryAfter = Date.distantPast
    private var artworkAttempts = 0
    private var musicAccessDenied = false
    private var latestMusicSnapshot: NowPlayingSnapshot?
    private var transientMusicFailures = 0
    private let musicMetadataSource = """
        tell application "Music"
            if it is running and player state is not stopped then
                set t to current track
                return {name of t as text, artist of t as text, album of t as text, duration of t, player position, player state as text}
            end if
        end tell
        """
    private let musicArtworkSource = """
        tell application "Music"
            if it is running and player state is not stopped then
                try
                    return raw data of artwork 1 of current track
                end try
            end if
        end tell
        """

    init() {
        Self.cleanupSessionCachesIfNeeded()
        let names = [
            "Title": "kMRMediaRemoteNowPlayingInfoTitle",
            "Artist": "kMRMediaRemoteNowPlayingInfoArtist",
            "Album": "kMRMediaRemoteNowPlayingInfoAlbum",
            "Artwork": "kMRMediaRemoteNowPlayingInfoArtworkData",
            "Duration": "kMRMediaRemoteNowPlayingInfoDuration",
            "Elapsed": "kMRMediaRemoteNowPlayingInfoElapsedTime",
            "Rate": "kMRMediaRemoteNowPlayingInfoPlaybackRate"
        ]
        for (name, symbol) in names {
            if let copied = SWCopyNowPlayingKey(symbol) {
                keys[name] = copied.takeRetainedValue() as String
            }
        }
    }

    func start() {
        pollTimer?.invalidate()
        pollTimer = nil
        lyricsTask?.cancel()
        lyricsTask = nil
        activeLyricsIdentity = nil
        isFetchingLyrics = false
        refreshCount = 0
        musicAccessDenied = false
        transientMusicFailures = 0
        generation += 1
        refresh()
        let timer = Timer(timeInterval: 1.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    func stop() {
        generation += 1
        pollTimer?.invalidate()
        pollTimer = nil
        lyricsTask?.cancel()
        lyricsTask = nil
        activeLyricsIdentity = nil
        isFetchingLyrics = false
        latestMusicSnapshot = nil
        transientMusicFailures = 0
        onSnapshot = nil
        onLyrics = nil
        onMusicAccessDenied = nil
    }

    func perform(_ command: NowPlayingControlCommand) {
        let musicRunning = NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == "com.apple.Music"
        }
        if musicRunning {
            let statement: String
            switch command {
            case .previous: statement = "previous track"
            case .togglePlayPause: statement = "playpause"
            case .next: statement = "next track"
            }
            var scriptError: NSDictionary?
            _ = NSAppleScript(
                source: "tell application \"Music\" to \(statement)"
            )?.executeAndReturnError(&scriptError)
        } else {
            switch command {
            case .previous: SWMediaRemoteSendCommand(5)
            case .togglePlayPause: SWMediaRemoteSendCommand(2)
            case .next: SWMediaRemoteSendCommand(4)
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            MainActor.assumeIsolated {
                self?.refresh()
            }
        }
    }

    func seek(to seconds: TimeInterval) {
        let safeSeconds = max(seconds, 0)
        let musicRunning = NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == "com.apple.Music"
        }
        guard musicRunning else { return }
        var scriptError: NSDictionary?
        let source = String(
            format: "tell application \"Music\" to set player position to %.3f",
            locale: Locale(identifier: "en_US_POSIX"),
            safeSeconds
        )
        _ = NSAppleScript(source: source)?.executeAndReturnError(&scriptError)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            MainActor.assumeIsolated {
                self?.refresh()
            }
        }
    }

    private func refresh() {
        refreshCount += 1
        if let musicSnapshot = appleMusicSnapshot() {
            consume(musicSnapshot)
            return
        }
        let musicIsRunning = NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == "com.apple.Music"
        }
        if musicIsRunning,
           transientMusicFailures > 0,
           transientMusicFailures < 3,
           let latestMusicSnapshot {
            // AppleScript can occasionally time out for one poll. Reuse the
            // last stable metadata instead of making lyrics flash out.
            consume(latestMusicSnapshot)
            return
        }
        if !musicIsRunning || transientMusicFailures == 0 {
            clearCurrentTrackCache()
        }
        if musicAccessDenied {
            return
        }

        // MediaRemote access is blocked on newer macOS releases. Keep a low-rate
        // fallback for older systems and other players that still expose it.
        guard refreshCount.isMultiple(of: 5) else {
            onSnapshot?(nil)
            activeLyricsIdentity = nil
            return
        }
        let currentGeneration = generation
        SWGetNowPlayingInfo { [weak self] information in
            let raw = information as NSDictionary?
            Task { @MainActor [weak self] in
                guard let self, self.generation == currentGeneration else { return }
                self.consume(raw)
            }
        }
    }

    private func consume(_ information: NSDictionary?) {
        guard let information else {
            onSnapshot?(nil)
            activeLyricsIdentity = nil
            return
        }

        let title = string(in: information, key: "Title", fallback: "Title")
        let artist = string(in: information, key: "Artist", fallback: "Artist")
        guard !title.isEmpty else {
            onSnapshot?(nil)
            return
        }
        let album = string(in: information, key: "Album", fallback: "Album")
        let duration = number(in: information, key: "Duration", fallback: "Duration") ?? 0
        let elapsed = number(in: information, key: "Elapsed", fallback: "ElapsedTime") ?? 0
        let rate = number(in: information, key: "Rate", fallback: "PlaybackRate") ?? 1
        let artwork: NSImage?
        if let data = value(in: information, key: "Artwork", fallback: "ArtworkData") as? Data {
            artwork = NSImage(data: data)
        } else {
            artwork = nil
        }

        let snapshot = NowPlayingSnapshot(
            title: title,
            artist: artist,
            album: album,
            artwork: artwork,
            duration: max(duration, 0),
            elapsed: max(elapsed, 0),
            playbackRate: rate
        )
        consume(snapshot)
    }

    private func appleMusicSnapshot() -> NowPlayingSnapshot? {
        guard NSWorkspace.shared.runningApplications.contains(where: {
            $0.bundleIdentifier == "com.apple.Music"
        }) else {
            if musicAccessDenied {
                musicAccessDenied = false
                onMusicAccessDenied?(false)
            }
            artworkIdentity = nil
            cachedArtwork = nil
            return nil
        }

        var scriptError: NSDictionary?
        let metadataScript = NSAppleScript(source: musicMetadataSource)
        if scriptError == nil {
            transientMusicFailures = 0
        }
        guard let descriptor = metadataScript?.executeAndReturnError(&scriptError),
              scriptError == nil,
              descriptor.numberOfItems >= 6,
              let title = descriptor.atIndex(1)?.stringValue,
              !title.isEmpty else {
            if scriptError != nil {
                transientMusicFailures += 1
            }
            // The script will only error while Music is running and playing when
            // macOS denies the Automation AppleEvent or its prompt is pending.
            let denied = scriptError != nil
            if denied != musicAccessDenied {
                musicAccessDenied = denied
                onMusicAccessDenied?(denied)
            }
            return nil
        }
        if musicAccessDenied {
            musicAccessDenied = false
            onMusicAccessDenied?(false)
        }
        transientMusicFailures = 0
        let artist = descriptor.atIndex(2)?.stringValue ?? ""
        let album = descriptor.atIndex(3)?.stringValue ?? ""
        let duration = descriptor.atIndex(4)?.doubleValue ?? 0
        let elapsed = descriptor.atIndex(5)?.doubleValue ?? 0
        let state = descriptor.atIndex(6)?.stringValue ?? "playing"
        let playbackRate: Double
        switch state {
        case "playing": playbackRate = 1
        case "paused": playbackRate = 0
        default: playbackRate = 1
        }

        let identity = "\(title.lowercased())|\(artist.lowercased())|\(album.lowercased())|\(Int(duration.rounded()))"
        let snapshot = NowPlayingSnapshot(
            title: title,
            artist: artist,
            album: album,
            artwork: artworkIdentity == identity ? cachedArtwork : nil,
            duration: duration,
            elapsed: elapsed,
            playbackRate: playbackRate
        )
        latestMusicSnapshot = snapshot

        if artworkIdentity != identity {
            let previousIdentity = artworkIdentity
            artworkIdentity = identity
            cachedArtwork = nil
            artworkAttempts = 0
            artworkRetryAfter = .distantPast
            if let data = readArtworkCache(identity: identity) {
                cachedArtwork = NSImage(data: data)
            }
            if let previousIdentity, previousIdentity != identity {
                removeArtworkCache(identity: previousIdentity)
            }
        }

        if cachedArtwork == nil,
           !artworkFetchInFlight,
           Date() >= artworkRetryAfter {
            artworkFetchInFlight = true
            let requestedIdentity = identity
            let requestedSnapshot = snapshot
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(120))
                guard let self else { return }
                guard self.artworkIdentity == requestedIdentity else {
                    self.artworkFetchInFlight = false
                    return
                }
                var artworkData = await self.fetchMusicArtworkWithRetry()
                if artworkData == nil {
                    artworkData = await self.fetchOnlineArtwork(
                        for: requestedSnapshot
                    )
                }
                self.artworkFetchInFlight = false
                self.artworkAttempts += 1
                if let artworkData {
                    self.cachedArtwork = NSImage(data: artworkData)
                    self.writeArtworkCache(artworkData, identity: requestedIdentity)
                    self.artworkRetryAfter = .distantPast
                } else if self.artworkAttempts < 3 {
                    self.artworkRetryAfter = Date().addingTimeInterval(3.0)
                } else {
                    // Some tracks genuinely have no embedded artwork. Back off
                    // instead of repeatedly reading a large AppleEvent.
                    self.artworkRetryAfter = Date().addingTimeInterval(20.0)
                    self.artworkAttempts = 0
                }
                guard let latest = self.latestMusicSnapshot,
                      latest.identity == requestedIdentity else { return }
                self.consume(
                    NowPlayingSnapshot(
                        title: latest.title,
                        artist: latest.artist,
                        album: latest.album,
                        artwork: self.cachedArtwork,
                        duration: latest.duration,
                        elapsed: latest.elapsed,
                        playbackRate: latest.playbackRate
                    )
                )
            }
        }
        return snapshot
    }

    private func fetchMusicArtworkWithRetry() async -> Data? {
        for attempt in 0..<3 {
            if Task.isCancelled { return nil }
            var scriptError: NSDictionary?
            let artworkScript = NSAppleScript(source: musicArtworkSource)
            if let descriptor = artworkScript?.executeAndReturnError(&scriptError),
               scriptError == nil,
               descriptor.data.count > 0 {
                return descriptor.data
            }
            if attempt < 2 {
                try? await Task.sleep(
                    for: .milliseconds(attempt == 0 ? 280 : 650)
                )
            }
        }
        return nil
    }

    private func fetchOnlineArtwork(
        for snapshot: NowPlayingSnapshot
    ) async -> Data? {
        let query = "\(snapshot.title) \(snapshot.artist)"
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }

        for country in ["TW", "US"] {
            var components = URLComponents(string: "https://itunes.apple.com/search")
            components?.queryItems = [
                URLQueryItem(name: "term", value: query),
                URLQueryItem(name: "entity", value: "song"),
                URLQueryItem(name: "limit", value: "12"),
                URLQueryItem(name: "country", value: country)
            ]
            guard let url = components?.url else { continue }
            var request = URLRequest(url: url)
            request.timeoutInterval = 6
            guard let responseData = try? await URLSession.shared.data(
                for: request
            ).0,
            let response = try? JSONDecoder().decode(
                ITunesSearchResponse.self,
                from: responseData
            ) else {
                continue
            }
            let matches = response.results.filter {
                Self.isConfidentArtworkMatch($0, snapshot: snapshot)
            }
            guard let best = matches.min(by: {
                Self.artworkMatchScore($0, snapshot: snapshot)
                    < Self.artworkMatchScore($1, snapshot: snapshot)
            }),
            let artworkURL = URL(string: best.artworkUrl100) else {
                continue
            }

            var artworkRequest = URLRequest(url: artworkURL)
            artworkRequest.timeoutInterval = 8
            if let data = try? await URLSession.shared.data(
                for: artworkRequest
            ).0, !data.isEmpty {
                return data
            }
        }
        return nil
    }

    nonisolated private static func normalizedMediaText(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    nonisolated private static func isConfidentArtworkMatch(
        _ result: ITunesSong,
        snapshot: NowPlayingSnapshot
    ) -> Bool {
        let wantedTitle = normalizedMediaText(snapshot.title)
        let wantedArtist = normalizedMediaText(snapshot.artist)
        let title = normalizedMediaText(result.trackName ?? "")
        let artist = normalizedMediaText(result.artistName ?? "")
        guard !title.isEmpty, !artist.isEmpty else { return false }
        let titleMatches = title == wantedTitle
            || title.contains(wantedTitle)
            || wantedTitle.contains(title)
        let artistMatches = wantedArtist.isEmpty
            || artist == wantedArtist
            || artist.contains(wantedArtist)
            || wantedArtist.contains(artist)
        return titleMatches && artistMatches
    }

    nonisolated private static func artworkMatchScore(
        _ result: ITunesSong,
        snapshot: NowPlayingSnapshot
    ) -> Int {
        var score = 0
        if normalizedMediaText(result.trackName ?? "")
            != normalizedMediaText(snapshot.title) {
            score += 4
        }
        if normalizedMediaText(result.artistName ?? "")
            != normalizedMediaText(snapshot.artist) {
            score += 3
        }
        if !snapshot.album.isEmpty,
           normalizedMediaText(result.collectionName ?? "")
            != normalizedMediaText(snapshot.album) {
            score += 2
        }
        return score
    }

    private func consume(_ snapshot: NowPlayingSnapshot) {
        onSnapshot?(snapshot)
        if activeLyricsIdentity != snapshot.identity {
            let previousIdentity = activeLyricsIdentity
            activeLyricsIdentity = snapshot.identity
            lyricsTask?.cancel()
            isFetchingLyrics = false
            if let previousIdentity, previousIdentity != snapshot.identity {
                removeLyricsCache(identity: previousIdentity)
            }
            loadLyrics(for: snapshot)
        }
    }

    private func string(in dictionary: NSDictionary, key: String, fallback: String) -> String {
        (value(in: dictionary, key: key, fallback: fallback) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private func number(in dictionary: NSDictionary, key: String, fallback: String) -> Double? {
        (value(in: dictionary, key: key, fallback: fallback) as? NSNumber)?.doubleValue
    }

    private func value(in dictionary: NSDictionary, key: String, fallback: String) -> Any? {
        if let mapped = keys[key], let value = dictionary[mapped] {
            return value
        }
        return dictionary[fallback] ?? dictionary["kMRMediaRemoteNowPlayingInfo\(fallback)"]
    }

    private func loadLyrics(for snapshot: NowPlayingSnapshot) {
        let identity = snapshot.identity
        if let cached = readCachedLyrics(identity: identity) {
            onLyrics?(identity, cached)
            return
        }
        guard !isFetchingLyrics else { return }
        isFetchingLyrics = true
        let urls = Self.lyricSearchURLs(for: snapshot)
        lyricsTask?.cancel()
        lyricsTask = Task { [weak self] in
            var parsed: [LyricLine] = []
            for url in urls {
                if Task.isCancelled { return }
                var request = URLRequest(url: url)
                request.timeoutInterval = 7
                request.setValue(
                    "SoundWaveTouchBar/1.0",
                    forHTTPHeaderField: "User-Agent"
                )
                guard let data = try? await URLSession.shared.data(for: request).0,
                      let lyrics = Self.selectLyrics(
                          from: data,
                          snapshot: snapshot
                      ) else {
                    continue
                }
                parsed = Self.parseLRC(lyrics)
                if !parsed.isEmpty { break }
            }
            guard let self,
                  !Task.isCancelled,
                  self.activeLyricsIdentity == identity else { return }
            self.isFetchingLyrics = false
            self.lyricsTask = nil
            self.writeCachedLyrics(parsed, identity: identity)
            self.onLyrics?(identity, parsed)
        }
    }

    nonisolated private static func lyricSearchURLs(
        for snapshot: NowPlayingSnapshot
    ) -> [URL] {
        var urls: [URL] = []
        var exact = URLComponents(string: "https://lrclib.net/api/search")
        exact?.queryItems = [
            URLQueryItem(name: "track_name", value: snapshot.title),
            URLQueryItem(name: "artist_name", value: snapshot.artist)
        ]
        if let url = exact?.url { urls.append(url) }

        let cleanTitle = snapshot.title
            .replacingOccurrences(
                of: #"\s*[\(\[]\s*(?:feat\.?|ft\.?|remaster(?:ed)?|live|radio edit|bonus track|version|mix)[^\)\]]*[\)\]]"#,
                with: "",
                options: [.regularExpression, .caseInsensitive]
            )
            .replacingOccurrences(
                of: #"\s+-\s+(?:remaster(?:ed)?|live|radio edit|bonus track).*$"#,
                with: "",
                options: [.regularExpression, .caseInsensitive]
            )
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var broad = URLComponents(string: "https://lrclib.net/api/search")
        broad?.queryItems = [
            URLQueryItem(
                name: "q",
                value: "\(cleanTitle) \(snapshot.artist)"
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            )
        ]
        if let url = broad?.url, !urls.contains(url) { urls.append(url) }
        return urls
    }

    nonisolated private static func selectLyrics(
        from data: Data,
        snapshot: NowPlayingSnapshot
    ) -> String? {
        guard let candidates = try? JSONDecoder().decode(
            [LRCLIBCandidate].self,
            from: data
        ) else {
            return nil
        }
        let best = candidates
            .filter { !($0.syncedLyrics ?? "").isEmpty }
            .min { first, second in
                candidateScore(first, snapshot: snapshot)
                    < candidateScore(second, snapshot: snapshot)
            }
        return best?.syncedLyrics
    }

    nonisolated private static func candidateScore(
        _ candidate: LRCLIBCandidate,
        snapshot: NowPlayingSnapshot
    ) -> Double {
        var score = 0.0
        if snapshot.duration > 0 {
            if let duration = candidate.duration {
                score += abs(duration - snapshot.duration)
            } else {
                score += 18
            }
        }
        if let album = candidate.albumName,
           !album.isEmpty,
           !snapshot.album.isEmpty,
           album.caseInsensitiveCompare(snapshot.album) != .orderedSame {
            score += 4
        }
        if let artist = candidate.artistName,
           !artist.isEmpty,
           !snapshot.artist.isEmpty,
           artist.caseInsensitiveCompare(snapshot.artist) != .orderedSame {
            score += 2
        }
        return score
    }

    nonisolated private static func parseLRC(_ source: String) -> [LyricLine] {
        let pattern = #"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let enhancedTagRegex = try? NSRegularExpression(
            pattern: #"<\d{1,3}:\d{2}(?:[.:]\d{1,3})?>"#
        )
        var result: [LyricLine] = []

        for rawLine in source.components(separatedBy: .newlines) {
            let range = NSRange(rawLine.startIndex..., in: rawLine)
            let matches = regex.matches(in: rawLine, range: range)
            guard !matches.isEmpty else { continue }
            var text = regex.stringByReplacingMatches(
                in: rawLine,
                range: range,
                withTemplate: ""
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            if let enhancedTagRegex {
                let textRange = NSRange(text.startIndex..., in: text)
                text = enhancedTagRegex.stringByReplacingMatches(
                    in: text,
                    range: textRange,
                    withTemplate: ""
                ).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard !text.isEmpty else { continue }

            for match in matches {
                guard let minuteRange = Range(match.range(at: 1), in: rawLine),
                      let secondRange = Range(match.range(at: 2), in: rawLine),
                      let minutes = Double(rawLine[minuteRange]),
                      let seconds = Double(rawLine[secondRange]) else { continue }
                var fraction = 0.0
                if match.range(at: 3).location != NSNotFound,
                   let fractionRange = Range(match.range(at: 3), in: rawLine) {
                    let digits = String(rawLine[fractionRange])
                    fraction = (Double(digits) ?? 0) / pow(10, Double(digits.count))
                }
                result.append(
                    LyricLine(
                        time: minutes * 60 + seconds + fraction,
                        text: ChineseTextSimplifier.convert(text)
                    )
                )
            }
        }
        let sorted = result.sorted { $0.time < $1.time }
        var grouped: [LyricLine] = []
        for line in sorted {
            if let last = grouped.last, abs(last.time - line.time) < 0.055 {
                if !last.text.contains(line.text) {
                    grouped[grouped.count - 1] = LyricLine(
                        time: min(last.time, line.time),
                        text: last.text + " / " + line.text
                    )
                }
            } else {
                grouped.append(line)
            }
        }
        return grouped
    }

    private func cacheURL(identity: String) -> URL? {
        guard let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else { return nil }
        let directory = base.appendingPathComponent(
            "SoundWaveTouchBar/Lyrics",
            isDirectory: true
        )
        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in identity.utf8 {
            hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
        }
        return directory.appendingPathComponent(String(hash, radix: 16) + ".json")
    }

    private func artworkCacheURL(identity: String) -> URL? {
        guard let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else { return nil }
        let directory = base.appendingPathComponent(
            "SoundWaveTouchBar/Artwork",
            isDirectory: true
        )
        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in identity.utf8 {
            hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
        }
        return directory.appendingPathComponent(
            String(hash, radix: 16) + ".artwork"
        )
    }

    private func readArtworkCache(identity: String) -> Data? {
        guard let url = artworkCacheURL(identity: identity) else { return nil }
        return try? Data(contentsOf: url)
    }

    private func writeArtworkCache(_ data: Data, identity: String) {
        guard let url = artworkCacheURL(identity: identity) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func removeArtworkCache(identity: String) {
        guard let url = artworkCacheURL(identity: identity) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func removeLyricsCache(identity: String) {
        guard let url = cacheURL(identity: identity) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func clearCurrentTrackCache() {
        if let artworkIdentity {
            removeArtworkCache(identity: artworkIdentity)
        }
        if let activeLyricsIdentity {
            removeLyricsCache(identity: activeLyricsIdentity)
        }
        artworkIdentity = nil
        activeLyricsIdentity = nil
        cachedArtwork = nil
        lyricsTask?.cancel()
        lyricsTask = nil
        isFetchingLyrics = false
    }

    private static func cleanupSessionCachesIfNeeded() {
        guard !didCleanupSessionCaches else { return }
        didCleanupSessionCaches = true
        let fileManager = FileManager.default
        guard let base = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else { return }
        for folder in ["Artwork", "Lyrics"] {
            let directory = base.appendingPathComponent(
                "SoundWaveTouchBar/\(folder)",
                isDirectory: true
            )
            if let files = try? fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
            ) {
                for file in files {
                    try? fileManager.removeItem(at: file)
                }
            }
        }
    }

    private func readCachedLyrics(identity: String) -> [LyricLine]? {
        guard let url = cacheURL(identity: identity), let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode([LyricLine].self, from: data)
            .map {
                LyricLine(
                    time: $0.time,
                    text: ChineseTextSimplifier.convert($0.text)
                )
            }
    }

    private func writeCachedLyrics(_ lyrics: [LyricLine], identity: String) {
        guard !lyrics.isEmpty,
              let url = cacheURL(identity: identity),
              let data = try? JSONEncoder().encode(lyrics) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

private struct LRCLIBCandidate: Decodable {
    let duration: TimeInterval?
    let syncedLyrics: String?
    let albumName: String?
    let artistName: String?
}

private struct ITunesSearchResponse: Decodable {
    let results: [ITunesSong]
}

private struct ITunesSong: Decodable {
    let trackName: String?
    let artistName: String?
    let collectionName: String?
    let artworkUrl100: String
}
