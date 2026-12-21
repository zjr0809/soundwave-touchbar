import AppKit
import QuartzCore

@MainActor
final class NowPlayingCardView: NSView {
    static let fixedSize = NSSize(width: 276, height: 326)

    private let artworkView = ArtworkView()
    private let titleLabel = NSTextField(labelWithString: "等待正在播放的音乐")
    private let artistLabel = NSTextField(labelWithString: "打开音乐、浏览器或视频播放器")
    private let previousLabel = NSTextField(labelWithString: "")
    private let currentLabel = NSTextField(labelWithString: "歌词会在全屏时自动同步")
    private let nextLabel = NSTextField(labelWithString: "")
    private let progressView = PlaybackProgressView()
    private let elapsedLabel = NSTextField(labelWithString: "0:00")
    private let durationLabel = NSTextField(labelWithString: "0:00")
    private let previousButton = CircleControlButton(symbol: "backward.end.fill")
    private let playPauseButton = CircleControlButton(symbol: "play.fill", emphasized: true)
    private let nextButton = CircleControlButton(symbol: "forward.end.fill")
    private let volumeControl = HoverVolumeControl()
    private let controlsStack = NSStackView()

    var onPrevious: (() -> Void)?
    var onPlayPause: (() -> Void)?
    var onNext: (() -> Void)?
    var onSeek: ((TimeInterval) -> Void)?
    var onThemeChange: ((ArtworkTheme) -> Void)?

    private var snapshot: NowPlayingSnapshot?
    private var referenceDate = Date()
    private var lyrics: [LyricLine] = []
    private var lyricsIdentity: String?
    private var lyricsLoading = false
    private var timer: Timer?
    private var currentLineIndex = -1
    private var seekPreviewTime: TimeInterval?
    private var themeIdentity: String?
    private var themeHasArtwork = false
    private var lyricAnimationToken = 0
    private var placeholderThemeActive = false
    private var placeholderColorTimer: Timer?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupView()
        startClock()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        timer?.invalidate()
        placeholderColorTimer?.invalidate()
    }

    override func mouseDown(with event: NSEvent) {
        // Keep the information card from triggering the fullscreen exit gesture.
    }

    func update(snapshot: NowPlayingSnapshot?) {
        self.snapshot = snapshot
        referenceDate = Date()
        seekPreviewTime = nil

        guard let snapshot else {
            titleLabel.stringValue = "等待正在播放的音乐"
            artistLabel.stringValue = "打开音乐、浏览器或视频播放器"
            artworkView.setArtwork(nil)
            lyrics = []
            lyricsIdentity = nil
            lyricsLoading = false
            currentLineIndex = -1
            previousLabel.stringValue = ""
            currentLabel.stringValue = "歌词会在全屏时自动同步"
            nextLabel.stringValue = ""
            progressView.progress = 0
            elapsedLabel.stringValue = "0:00"
            durationLabel.stringValue = "0:00"
            setPlaybackButton(isPlaying: false)
            if !placeholderThemeActive {
                placeholderThemeActive = true
                applyTheme(.random())
            }
            startPlaceholderColorTimer()
            themeIdentity = nil
            themeHasArtwork = false
            return
        }

        placeholderThemeActive = false
        stopPlaceholderColorTimer()
        titleLabel.stringValue = snapshot.title
        artistLabel.stringValue = [snapshot.artist, snapshot.album]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        artworkView.setArtwork(snapshot.artwork)
        durationLabel.stringValue = Self.timeString(snapshot.duration)
        setPlaybackButton(isPlaying: snapshot.playbackRate > 0.01)
        if themeIdentity != snapshot.identity {
            themeIdentity = snapshot.identity
            themeHasArtwork = false
            applyTheme(snapshot.artwork == nil ? .random() : .fallback)
        }
        if let artwork = snapshot.artwork, !themeHasArtwork {
            themeHasArtwork = true
            themeIdentity = snapshot.identity
            applyTheme(.extract(from: artwork))
        }
        if lyricsIdentity != snapshot.identity {
            lyrics = []
            lyricsIdentity = snapshot.identity
            lyricsLoading = false
            currentLineIndex = -1
            previousLabel.stringValue = ""
            currentLabel.stringValue = "正在匹配同步歌词…"
            nextLabel.stringValue = ""
        }
        updatePlayback()
    }

    func updateLyrics(identity: String, lines: [LyricLine]) {
        guard snapshot?.identity == identity else { return }
        lyrics = lines
        lyricsIdentity = identity
        lyricsLoading = false
        currentLineIndex = -1
        if lines.isEmpty {
            previousLabel.stringValue = ""
            currentLabel.stringValue = "暂无同步歌词"
            nextLabel.stringValue = "音乐与封面仍会正常显示"
        } else {
            updatePlayback()
        }
    }

    func showAppleMusicPermissionNeeded() {
        titleLabel.stringValue = "需要 Apple Music 权限"
        artistLabel.stringValue = "系统设置 → 隐私与安全性 → 自动化"
        previousLabel.stringValue = ""
        currentLabel.stringValue = "请允许“声浪”控制 Apple Music"
        nextLabel.stringValue = "授权后封面和歌词会自动出现"
        artworkView.setArtwork(nil)
    }

    private func setupView() {
        translatesAutoresizingMaskIntoConstraints = false

        artworkView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(artworkView)

        configure(titleLabel, size: 13.5, weight: .bold, color: .white)
        configure(artistLabel, size: 9.5, weight: .medium, color: .white.withAlphaComponent(0.64))
        configure(previousLabel, size: 9.5, weight: .medium, color: .white.withAlphaComponent(0.30))
        configure(currentLabel, size: 14, weight: .semibold, color: .white)
        configure(nextLabel, size: 9.5, weight: .medium, color: .white.withAlphaComponent(0.38))
        configure(elapsedLabel, size: 8, weight: .medium, color: .white.withAlphaComponent(0.50))
        configure(durationLabel, size: 8, weight: .medium, color: .white.withAlphaComponent(0.50))
        titleLabel.alignment = .center
        artistLabel.alignment = .center
        previousLabel.alignment = .center
        currentLabel.alignment = .center
        nextLabel.alignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        artistLabel.lineBreakMode = .byTruncatingTail
        currentLabel.maximumNumberOfLines = 2
        currentLabel.cell?.wraps = true
        currentLabel.cell?.truncatesLastVisibleLine = true

        let divider = NSView()
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.09).cgColor

        [
            titleLabel, artistLabel, divider,
            previousLabel, currentLabel, nextLabel,
            progressView, elapsedLabel, durationLabel
        ].forEach(addSubview)
        progressView.translatesAutoresizingMaskIntoConstraints = false
        progressView.onSeekPreview = { [weak self] fraction in
            guard let self, let snapshot = self.snapshot else { return }
            self.seekPreviewTime = snapshot.duration * TimeInterval(fraction)
            self.updatePlayback()
        }
        progressView.onSeekCommit = { [weak self] fraction in
            guard let self, let snapshot = self.snapshot else { return }
            let target = snapshot.duration * TimeInterval(fraction)
            self.seekPreviewTime = target
            self.updatePlayback()
            self.onSeek?(target)
        }

        previousButton.target = self
        previousButton.action = #selector(previousPressed)
        playPauseButton.target = self
        playPauseButton.action = #selector(playPausePressed)
        nextButton.target = self
        nextButton.action = #selector(nextPressed)
        controlsStack.translatesAutoresizingMaskIntoConstraints = false
        controlsStack.orientation = .horizontal
        controlsStack.alignment = .centerY
        controlsStack.spacing = 7
        controlsStack.addArrangedSubview(previousButton)
        controlsStack.addArrangedSubview(playPauseButton)
        controlsStack.addArrangedSubview(nextButton)
        controlsStack.addArrangedSubview(volumeControl)
        controlsStack.setHuggingPriority(.required, for: .horizontal)
        addSubview(controlsStack)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.fixedSize.width),
            heightAnchor.constraint(equalToConstant: Self.fixedSize.height),

            artworkView.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            artworkView.centerXAnchor.constraint(equalTo: centerXAnchor),
            artworkView.widthAnchor.constraint(equalToConstant: 92),
            artworkView.heightAnchor.constraint(equalToConstant: 92),

            titleLabel.topAnchor.constraint(equalTo: artworkView.bottomAnchor, constant: 8),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            titleLabel.heightAnchor.constraint(equalToConstant: 18),

            artistLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 1),
            artistLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            artistLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            artistLabel.heightAnchor.constraint(equalToConstant: 14),

            divider.topAnchor.constraint(equalTo: artistLabel.bottomAnchor, constant: 7),
            divider.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 28),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -28),
            divider.heightAnchor.constraint(equalToConstant: 1),

            previousLabel.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 16),
            previousLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            previousLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            previousLabel.heightAnchor.constraint(equalToConstant: 13),

            currentLabel.topAnchor.constraint(equalTo: previousLabel.bottomAnchor, constant: 1),
            currentLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            currentLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            currentLabel.heightAnchor.constraint(equalToConstant: 38),

            nextLabel.topAnchor.constraint(equalTo: currentLabel.bottomAnchor, constant: 1),
            nextLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            nextLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            nextLabel.heightAnchor.constraint(equalToConstant: 13),

            controlsStack.centerXAnchor.constraint(equalTo: centerXAnchor),
            controlsStack.bottomAnchor.constraint(equalTo: progressView.topAnchor, constant: -7),
            controlsStack.heightAnchor.constraint(equalToConstant: 28),

            progressView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 30),
            progressView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -30),
            progressView.bottomAnchor.constraint(equalTo: elapsedLabel.topAnchor, constant: -5),
            progressView.heightAnchor.constraint(equalToConstant: 12),

            elapsedLabel.leadingAnchor.constraint(equalTo: progressView.leadingAnchor),
            elapsedLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9),
            elapsedLabel.widthAnchor.constraint(equalToConstant: 42),

            durationLabel.trailingAnchor.constraint(equalTo: progressView.trailingAnchor),
            durationLabel.centerYAnchor.constraint(equalTo: elapsedLabel.centerYAnchor),
            durationLabel.widthAnchor.constraint(equalToConstant: 42)
        ])
    }

    @objc private func previousPressed() {
        onPrevious?()
    }

    @objc private func playPausePressed() {
        onPlayPause?()
    }

    @objc private func nextPressed() {
        onNext?()
    }

    private func setPlaybackButton(isPlaying: Bool) {
        playPauseButton.setSymbol(isPlaying ? "pause.fill" : "play.fill")
    }

    private func configure(
        _ label: NSTextField,
        size: CGFloat,
        weight: NSFont.Weight,
        color: NSColor
    ) {
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.drawsBackground = false
        label.isBezeled = false
        label.isEditable = false
        label.isSelectable = false
        label.lineBreakMode = .byTruncatingTail
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.86)
        shadow.shadowBlurRadius = 8
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        label.shadow = shadow
    }

    private func startClock() {
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updatePlayback()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func updatePlayback() {
        guard let snapshot else { return }
        let elapsed: TimeInterval
        if let seekPreviewTime {
            elapsed = seekPreviewTime
        } else if snapshot.playbackRate > 0.01 {
            elapsed = snapshot.elapsed
                + Date().timeIntervalSince(referenceDate) * snapshot.playbackRate
        } else {
            elapsed = snapshot.elapsed
        }
        let boundedElapsed = min(max(elapsed, 0), max(snapshot.duration, 0))
        elapsedLabel.stringValue = Self.timeString(boundedElapsed)
        progressView.progress = snapshot.duration > 0
            ? CGFloat(boundedElapsed / snapshot.duration)
            : 0
        updateLyricLine(at: boundedElapsed)
    }

    private func applyTheme(_ theme: ArtworkTheme) {
        progressView.applyTheme(theme)
        volumeControl.applyTheme(theme)
        onThemeChange?(theme)
    }

    private func startPlaceholderColorTimer() {
        guard placeholderColorTimer == nil else { return }
        let colorTimer = Timer(timeInterval: 6.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.placeholderThemeActive else { return }
                self.applyTheme(.random())
            }
        }
        RunLoop.main.add(colorTimer, forMode: .common)
        placeholderColorTimer = colorTimer
    }

    private func stopPlaceholderColorTimer() {
        placeholderColorTimer?.invalidate()
        placeholderColorTimer = nil
    }

    private func updateLyricLine(at elapsed: TimeInterval) {
        guard !lyrics.isEmpty else { return }
        var index = -1
        for (lineIndex, line) in lyrics.enumerated() {
            if line.time <= elapsed + 0.12 {
                index = lineIndex
            } else {
                break
            }
        }
        guard index != currentLineIndex else { return }
        currentLineIndex = index
        let previousText: String
        let currentText: String
        let nextText: String
        if index >= 0 {
            previousText = index > 0 ? lyrics[index - 1].text : ""
            currentText = lyrics[index].text
            nextText = index + 1 < lyrics.count ? lyrics[index + 1].text : ""
        } else {
            previousText = ""
            currentText = lyrics[0].text
            nextText = lyrics.count > 1 ? lyrics[1].text : ""
        }
        animateLyrics(
            previous: previousText,
            current: currentText,
            next: nextText
        )
    }

    private func animateLyrics(
        previous: String,
        current: String,
        next: String
    ) {
        lyricAnimationToken += 1
        let token = lyricAnimationToken
        let labels = [previousLabel, currentLabel, nextLabel]
        labels.forEach { $0.layer?.removeAllAnimations() }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.11
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            labels.forEach { $0.animator().alphaValue = 0 }
        } completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.lyricAnimationToken == token else { return }
                self.previousLabel.stringValue = previous
                self.currentLabel.stringValue = current
                self.nextLabel.stringValue = next
                for label in labels {
                    label.layer?.transform = CATransform3DMakeTranslation(0, -5, 0)
                    label.alphaValue = 0
                    let slide = CABasicAnimation(keyPath: "transform.translation.y")
                    slide.fromValue = -5
                    slide.toValue = 0
                    slide.duration = label === self.currentLabel ? 0.25 : 0.20
                    slide.timingFunction = CAMediaTimingFunction(
                        name: .easeOut
                    )
                    label.layer?.transform = CATransform3DIdentity
                    label.layer?.add(slide, forKey: "lyricSlide")
                }
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.22
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    labels.forEach { $0.animator().alphaValue = 1 }
                }
            }
        }
    }

    private static func timeString(_ seconds: TimeInterval) -> String {
        let value = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", value / 60, value % 60)
    }
}

@MainActor
private final class CircleControlButton: NSButton {
    private var tracking: NSTrackingArea?
    private let emphasized: Bool

    init(symbol: String, emphasized: Bool = false) {
        self.emphasized = emphasized
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        isBordered = false
        bezelStyle = .inline
        imagePosition = .imageOnly
        imageScaling = .scaleProportionallyDown
        focusRingType = .none
        wantsLayer = true
        layer?.cornerRadius = emphasized ? 15 : 14
        layer?.masksToBounds = true
        layer?.backgroundColor = (
            emphasized
                ? NSColor.white.withAlphaComponent(0.16)
                : NSColor.white.withAlphaComponent(0.085)
        ).cgColor
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.11).cgColor
        setSymbol(symbol)
        let diameter: CGFloat = emphasized ? 30 : 28
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: diameter),
            heightAnchor.constraint(equalToConstant: diameter)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking {
            removeTrackingArea(tracking)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.23).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = (
            emphasized
                ? NSColor.white.withAlphaComponent(0.16)
                : NSColor.white.withAlphaComponent(0.085)
        ).cgColor
    }

    func setSymbol(_ name: String) {
        let configuration = NSImage.SymbolConfiguration(
            pointSize: emphasized ? 11 : 10,
            weight: .bold
        )
        image = NSImage(
            systemSymbolName: name,
            accessibilityDescription: name
        )?.withSymbolConfiguration(configuration)
        contentTintColor = .white.withAlphaComponent(0.92)
    }
}

@MainActor
private final class HoverVolumeControl: NSView {
    private let iconView = NSImageView()
    private let volumeBar = VolumeBarView()
    private var widthConstraint: NSLayoutConstraint!
    private var tracking: NSTrackingArea?
    private var isExpanded = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.085).cgColor
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.11).cgColor

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.image = NSImage(
            systemSymbolName: "speaker.wave.2.fill",
            accessibilityDescription: "音量"
        )?.withSymbolConfiguration(
            NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        )
        iconView.contentTintColor = NSColor.white.withAlphaComponent(0.92)
        iconView.imageScaling = .scaleProportionallyDown
        addSubview(iconView)

        volumeBar.translatesAutoresizingMaskIntoConstraints = false
        volumeBar.alphaValue = 0
        volumeBar.isHidden = true
        volumeBar.onVolumeChange = { value in
            SystemVolumeController.setOutputVolume(value)
        }
        volumeBar.onDragEnded = { [weak self] in
            self?.collapseIfMouseIsOutside()
        }
        addSubview(volumeBar)

        widthConstraint = widthAnchor.constraint(equalToConstant: 28)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 28),
            widthConstraint,
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20),
            volumeBar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 29),
            volumeBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -9),
            volumeBar.centerYAnchor.constraint(equalTo: centerYAnchor),
            volumeBar.heightAnchor.constraint(equalToConstant: 20)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking {
            removeTrackingArea(tracking)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        setExpanded(true)
    }

    override func mouseExited(with event: NSEvent) {
        guard NSEvent.pressedMouseButtons == 0 else { return }
        setExpanded(false)
    }

    func applyTheme(_ theme: ArtworkTheme) {
        volumeBar.applyTheme(theme)
    }

    private func setExpanded(_ expanded: Bool) {
        guard expanded != isExpanded else { return }
        isExpanded = expanded
        layer?.backgroundColor = NSColor.white.withAlphaComponent(
            expanded ? 0.14 : 0.085
        ).cgColor

        if expanded {
            volumeBar.isHidden = false
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            widthConstraint.animator().constant = expanded ? 142 : 28
            volumeBar.animator().alphaValue = expanded ? 1 : 0
            superview?.layoutSubtreeIfNeeded()
        } completionHandler: { [weak self] in
            Task { @MainActor in
                if self?.isExpanded == false {
                    self?.volumeBar.isHidden = true
                }
            }
        }
    }

    private func collapseIfMouseIsOutside() {
        let location = window?.mouseLocationOutsideOfEventStream ?? .zero
        let local = convert(location, from: nil)
        if !bounds.contains(local) {
            setExpanded(false)
        }
    }
}

@MainActor
private final class VolumeBarView: NSView {
    private let trackLayer = CALayer()
    private let fillGradient = CAGradientLayer()
    var onVolumeChange: ((Float) -> Void)?
    var onDragEnded: (() -> Void)?

    private var progress: CGFloat = CGFloat(SystemVolumeController.outputVolume()) {
        didSet {
            progress = min(max(progress, 0), 1)
            needsLayout = true
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        trackLayer.backgroundColor = NSColor.white.withAlphaComponent(0.16).cgColor
        trackLayer.cornerRadius = 2.5
        layer?.addSublayer(trackLayer)

        fillGradient.colors = [
            NSColor.systemCyan.cgColor,
            NSColor.systemBlue.cgColor,
            NSColor.systemPink.cgColor
        ]
        fillGradient.startPoint = CGPoint(x: 0, y: 0.5)
        fillGradient.endPoint = CGPoint(x: 1, y: 0.5)
        fillGradient.cornerRadius = 2.5
        layer?.addSublayer(fillGradient)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let trackRect = CGRect(x: 0, y: bounds.midY - 2.5, width: bounds.width, height: 5)
        trackLayer.frame = trackRect
        fillGradient.frame = CGRect(
            x: trackRect.minX,
            y: trackRect.minY,
            width: trackRect.width * progress,
            height: trackRect.height
        )
        CATransaction.commit()
    }

    func applyTheme(_ theme: ArtworkTheme) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fillGradient.colors = [theme.primary, theme.secondary]
        trackLayer.backgroundColor = theme.track
        CATransaction.commit()
    }

    override func mouseDown(with event: NSEvent) {
        updateVolume(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        updateVolume(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        updateVolume(with: event)
        onDragEnded?()
    }

    private func updateVolume(with event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)
        progress = location.x / max(bounds.width, 1)
        onVolumeChange?(Float(progress))
    }
}

@MainActor
private final class ArtworkView: NSView {
    private let gradient = CAGradientLayer()
    private let imageLayer = CALayer()
    private let symbolView = NSImageView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 15
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.15).cgColor

        gradient.colors = [
            NSColor.systemTeal.cgColor,
            NSColor.systemBlue.cgColor,
            NSColor.systemPurple.cgColor
        ]
        gradient.startPoint = CGPoint(x: 0, y: 1)
        gradient.endPoint = CGPoint(x: 1, y: 0)
        layer?.addSublayer(gradient)

        imageLayer.contentsGravity = .resizeAspectFill
        imageLayer.masksToBounds = true
        layer?.addSublayer(imageLayer)

        symbolView.translatesAutoresizingMaskIntoConstraints = false
        symbolView.image = NSImage(
            systemSymbolName: "music.note",
            accessibilityDescription: "正在播放"
        )
        symbolView.contentTintColor = NSColor.white.withAlphaComponent(0.88)
        symbolView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(symbolView)
        NSLayoutConstraint.activate([
            symbolView.centerXAnchor.constraint(equalTo: centerXAnchor),
            symbolView.centerYAnchor.constraint(equalTo: centerYAnchor),
            symbolView.widthAnchor.constraint(equalToConstant: 42),
            symbolView.heightAnchor.constraint(equalToConstant: 42)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        gradient.frame = bounds
        imageLayer.frame = bounds
    }

    func setArtwork(_ image: NSImage?) {
        guard let cgImage = image?.cgImage(
            forProposedRect: nil,
            context: nil,
            hints: nil
        ) else {
            imageLayer.contents = nil
            gradient.isHidden = false
            symbolView.isHidden = false
            return
        }
        imageLayer.contents = cgImage
        gradient.isHidden = true
        symbolView.isHidden = true
    }
}

@MainActor
private final class PlaybackProgressView: NSView {
    private let trackLayer = CALayer()
    private let fillGradient = CAGradientLayer()
    var onSeekPreview: ((CGFloat) -> Void)?
    var onSeekCommit: ((CGFloat) -> Void)?

    var progress: CGFloat = 0 {
        didSet {
            progress = min(max(progress, 0), 1)
            needsLayout = true
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        trackLayer.backgroundColor = NSColor.white.withAlphaComponent(0.12).cgColor
        trackLayer.cornerRadius = 2
        layer?.addSublayer(trackLayer)

        fillGradient.colors = [
            NSColor.systemCyan.cgColor,
            NSColor.systemBlue.cgColor,
            NSColor.systemPink.cgColor
        ]
        fillGradient.startPoint = CGPoint(x: 0, y: 0.5)
        fillGradient.endPoint = CGPoint(x: 1, y: 0.5)
        fillGradient.cornerRadius = 2
        layer?.addSublayer(fillGradient)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let trackRect = CGRect(
            x: bounds.minX,
            y: bounds.midY - 2.5,
            width: bounds.width,
            height: 5
        )
        trackLayer.frame = trackRect
        fillGradient.frame = CGRect(
            x: trackRect.minX,
            y: trackRect.minY,
            width: trackRect.width * min(max(progress, 0), 1),
            height: trackRect.height
        )
        CATransaction.commit()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    func applyTheme(_ theme: ArtworkTheme) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fillGradient.colors = [theme.primary, theme.secondary]
        trackLayer.backgroundColor = theme.track
        CATransaction.commit()
    }

    override func mouseDown(with event: NSEvent) {
        updateProgress(with: event, commit: false)
    }

    override func mouseDragged(with event: NSEvent) {
        updateProgress(with: event, commit: false)
    }

    override func mouseUp(with event: NSEvent) {
        updateProgress(with: event, commit: true)
    }

    private func updateProgress(with event: NSEvent, commit: Bool) {
        let location = convert(event.locationInWindow, from: nil)
        let value = min(max(location.x / max(bounds.width, 1), 0), 1)
        progress = value
        if commit {
            onSeekCommit?(value)
        } else {
            onSeekPreview?(value)
        }
    }
}
