import AppKit
import CoreText
import QuartzCore

final class SpectrumRenderer: NSView {
    private static let deviceRGB = CGColorSpaceCreateDeviceRGB()
    let model: AppModel
    let audioState: AudioVisualState
    private var timer: Timer?
    private var displayLevels = [Float](repeating: 0, count: SpectrumAnalyzer.bandCount)
    private var displayPeaks = [Float](repeating: 0, count: SpectrumAnalyzer.bandCount)
    private var displayRMS: Float = 0
    private var displayBass: Float = 0
    private var displayTreble: Float = 0
    private var lastTick = CACurrentMediaTime()
    private var pulsePhase: Float = 0
    private var palettePhase: Float = 0
    private var fireworkSparks: [FireworkSpark] = []
    private var echoRings: [AudioEchoRing] = []
    private var fireworkCooldown: Float = 0
    private var echoCooldown: Float = 0
    private var previousBass: Float = 0
    private var animatedWallpaperPrimary: RGBColor?
    private var animatedWallpaperSecondary: RGBColor?
    private var targetWallpaperBackdrop: CGImage?
    private var displayedWallpaperBackdrop: CGImage?
    private var outgoingWallpaperBackdrop: CGImage?
    private var wallpaperBackdropTransition: Float = 1
    private var displayedTouchBarLyric: String?
    private var outgoingTouchBarLyric: String?
    private var touchBarLyricRevision = -1
    private var touchBarLyricTransition: Float = 1
    private var cachedTouchBarLyricText: String?
    private var cachedTouchBarLyricLine: CTLine?
    private let touchBarInteractive: Bool
    private let fullscreenMode: Bool
    private let primaryClickAction: (() -> Void)?

    init(
        model: AppModel,
        audioState: AudioVisualState,
        touchBarInteractive: Bool = false,
        fullscreenMode: Bool = false,
        primaryClickAction: (() -> Void)? = nil
    ) {
        self.model = model
        self.audioState = audioState
        self.touchBarInteractive = touchBarInteractive
        self.fullscreenMode = fullscreenMode
        self.primaryClickAction = primaryClickAction
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerRadius = (touchBarInteractive || fullscreenMode) ? 0 : 6
        layer?.backgroundColor = NSColor.black.cgColor
        if touchBarInteractive {
            let click = NSClickGestureRecognizer(
                target: self,
                action: #selector(handleTouchBarClick(_:))
            )
            addGestureRecognizer(click)
        } else if primaryClickAction != nil {
            let click = NSClickGestureRecognizer(
                target: self,
                action: #selector(handlePrimaryClick)
            )
            addGestureRecognizer(click)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        timer?.invalidate()
    }

    override var isOpaque: Bool { true }

    @objc private func handleTouchBarClick(_ gesture: NSClickGestureRecognizer) {
        guard touchBarInteractive, bounds.width > 0 else { return }
        let position = gesture.location(in: self).x / bounds.width
        if position < 1.0 / 3.0 {
            model.performPlaybackCommand(.previous)
        } else if position < 2.0 / 3.0 {
            model.performPlaybackCommand(.togglePlayPause)
        } else {
            model.performPlaybackCommand(.next)
        }
    }

    @objc private func handlePrimaryClick() {
        primaryClickAction?()
    }

    override func mouseDown(with event: NSEvent) {
        if let primaryClickAction, !touchBarInteractive {
            primaryClickAction()
        } else {
            super.mouseDown(with: event)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            startTimer()
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    private func startTimer() {
        guard timer == nil else { return }
        lastTick = CACurrentMediaTime()
        // The large window preview does not need the physical bar's 30 fps budget.
        let framesPerSecond: Double = fullscreenMode ? 20 : (touchBarInteractive ? 24 : 12)
        let newTimer = Timer(timeInterval: 1.0 / framesPerSecond, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick()
            }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = Float(min(max(now - lastTick, 1.0 / 120.0), 0.1))
        lastTick = now
        pulsePhase += dt
        if model.animateColors {
            palettePhase = (palettePhase + dt * 0.065).truncatingRemainder(dividingBy: 1)
        }
        let snapshot = audioState.snapshot()
        let smoothing = Float(model.smoothing)
        let attack = 1 - pow(max(smoothing * 0.22, 0.035), dt * 60)
        let release = 1 - pow(min(smoothing + 0.37, 0.96), dt * 60)
        let sensitivity = Float(model.sensitivity)
        let beatDrive: Float = model.beatBoost ? 0.86 + displayBass * 0.38 : 1

        for index in displayLevels.indices {
            let raw = min(max((snapshot.levels[index] - 0.025) * sensitivity * beatDrive, 0), 1)
            let current = displayLevels[index]
            let response = raw > current ? attack : release
            displayLevels[index] += (raw - current) * min(max(response * 0.72, 0.02), 0.92)
            displayPeaks[index] = max(displayLevels[index], displayPeaks[index] - dt * 0.34)
        }
        displayRMS += (min(snapshot.rms * sensitivity, 1) - displayRMS) * 0.22
        displayBass += (min(snapshot.bass * sensitivity, 1) - displayBass) * 0.22
        displayTreble += (min(snapshot.treble * sensitivity, 1) - displayTreble) * 0.22
        if let current = animatedWallpaperPrimary,
           let secondary = animatedWallpaperSecondary {
            let response = min(1, dt * 2.2)
            animatedWallpaperPrimary = mixRGB(
                current,
                model.wallpaperPrimary,
                response
            )
            animatedWallpaperSecondary = mixRGB(
                secondary,
                model.wallpaperSecondary,
                response
            )
        } else {
            animatedWallpaperPrimary = model.wallpaperPrimary
            animatedWallpaperSecondary = model.wallpaperSecondary
        }
        let newBackdrop = model.wallpaperBackdrop
        if newBackdrop !== targetWallpaperBackdrop {
            outgoingWallpaperBackdrop = displayedWallpaperBackdrop
            displayedWallpaperBackdrop = newBackdrop
            targetWallpaperBackdrop = newBackdrop
            wallpaperBackdropTransition = 0
        }
        if wallpaperBackdropTransition < 1 {
            wallpaperBackdropTransition = min(
                1,
                wallpaperBackdropTransition + dt / 0.85
            )
            if wallpaperBackdropTransition >= 1 {
                outgoingWallpaperBackdrop = nil
            }
        }
        updateAudioEffects(dt: dt)
        updateTouchBarLyric(dt: dt)
        needsDisplay = true
    }

    private func updateTouchBarLyric(dt: Float) {
        guard touchBarInteractive else { return }
        let lyric = model.touchBarLyricState.snapshot()
        if lyric.revision != touchBarLyricRevision {
            touchBarLyricRevision = lyric.revision
            outgoingTouchBarLyric = displayedTouchBarLyric
            displayedTouchBarLyric = lyric.text
            cachedTouchBarLyricText = nil
            cachedTouchBarLyricLine = nil
            touchBarLyricTransition = 0
        }
        if touchBarLyricTransition < 1 {
            touchBarLyricTransition = min(1, touchBarLyricTransition + dt / 0.30)
            if touchBarLyricTransition >= 1 {
                outgoingTouchBarLyric = nil
            }
        }
    }

    private func updateAudioEffects(dt: Float) {
        fireworkCooldown = max(0, fireworkCooldown - dt)
        echoCooldown = max(0, echoCooldown - dt)
        let bassRise = displayBass - previousBass
        let beatHit = displayBass > 0.22
            && (bassRise > 0.012 || displayBass > 0.52)
        let musicFlowing = displayRMS > 0.14 && displayBass > 0.12

        if beatHit || musicFlowing {
            if model.style == .fireworks, fireworkCooldown <= 0 {
                spawnFireworkBurst()
                fireworkCooldown = max(0.20, 0.52 - displayBass * 0.28)
            }
            if model.style == .echoes, echoCooldown <= 0 {
                spawnEchoRings()
                echoCooldown = max(0.28, 0.74 - displayBass * 0.36)
            }
        }

        previousBass += (displayBass - previousBass) * min(1, dt * 10)

        for index in fireworkSparks.indices {
            fireworkSparks[index].age += dt
            fireworkSparks[index].x += fireworkSparks[index].vx * dt
            fireworkSparks[index].y += fireworkSparks[index].vy * dt
            fireworkSparks[index].vy -= (fullscreenMode ? 0.46 : 1.35) * dt
        }
        fireworkSparks.removeAll { $0.age >= $0.life }
        if fireworkSparks.count > 220 {
            fireworkSparks.removeFirst(fireworkSparks.count - 220)
        }

        for index in echoRings.indices {
            echoRings[index].age += dt
        }
        echoRings.removeAll { $0.age > $0.life + $0.delay }
    }

    private func spawnFireworkBurst() {
        let centerX = Float.random(in: 0.08...0.92)
        let centerY = fullscreenMode
            ? Float.random(in: 0.12...0.84)
            : Float.random(in: 0.30...0.47)
        let count = 32 + Int(displayBass * 20)
        let baseHue = Float.random(in: 0...1)
        let verticalVelocityScale: Float = fullscreenMode ? 0.48 : 1

        for index in 0..<count {
            let progress = Float(index) / Float(count)
            let angle = progress * Float.pi * 2 + Float.random(in: -0.16...0.16)
            let variation = Float.random(in: 0.68...1.04)
            let horizontalSpeed = cos(angle) * (0.11 + Float.random(in: 0...0.15)) * variation
            let verticalSpeed = sin(angle)
                * (0.82 + displayBass * 0.65)
                * variation
                * verticalVelocityScale
            fireworkSparks.append(
                FireworkSpark(
                    x: centerX,
                    y: centerY,
                    vx: horizontalSpeed,
                    vy: verticalSpeed + (fullscreenMode ? 0.10 : 0.18),
                    age: 0,
                    life: 0.96 + variation * 0.68,
                    color: (baseHue + progress * 0.24).truncatingRemainder(dividingBy: 1),
                    size: 0.86 + variation * 0.60
                )
            )
        }
    }

    private func spawnEchoRings() {
        let centerX = Float.random(in: 0.08...0.92)
        let centerY = fullscreenMode
            ? Float.random(in: 0.15...0.85)
            : 0.5
        let baseHue = Float.random(in: 0...1)
        let count = displayBass > 0.66 ? 5 : 4

        for index in 0..<count {
            echoRings.append(
                AudioEchoRing(
                    centerX: centerX,
                    centerY: centerY,
                    age: 0,
                    delay: Float(index) * 0.115,
                    life: 0.96 + displayBass * 0.34,
                    maxRadius: 0.86 + displayBass * 1.2 + Float(index) * 0.10,
                    color: (baseHue + Float(index) * 0.055)
                        .truncatingRemainder(dividingBy: 1)
                )
            )
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        if model.backgroundEnabled {
            drawWallpaperBackground(in: context)
        } else {
            drawBackground(in: context)
        }
        if fullscreenMode, model.style != .wallpaper {
            drawFullscreenAmbientSpectrum(in: context)
        }

        switch model.style {
        case .wave:
            drawWave(in: context)
        case .bars:
            drawBars(in: context)
        case .mirror:
            drawMirror(in: context)
        case .ridges:
            drawRidges(in: context)
        case .pulse:
            drawPulse(in: context)
        case .matrix:
            drawMatrix(in: context)
        case .ripple:
            drawRipple(in: context)
        case .meteors:
            drawMeteors(in: context)
        case .prism:
            drawPrism(in: context)
        case .flame:
            drawFlames(in: context)
        case .fireworks:
            drawFireworks(in: context)
        case .echoes:
            drawEchoes(in: context)
        case .auroraCurtain:
            drawAuroraCurtain(in: context)
        case .vortex:
            drawVortex(in: context)
        case .helix:
            drawHelix(in: context)
        case .wallpaper:
            drawWallpaperVisualization(in: context)
        }

        if touchBarInteractive,
           displayedTouchBarLyric != nil || outgoingTouchBarLyric != nil {
            drawTouchBarLyric(in: context)
        }
        drawGlassHighlight(in: context)
    }

    private func drawBackground(in context: CGContext) {
        let bounds = bounds
        let colors = [
            CGColor(red: 0.018, green: 0.022, blue: 0.034, alpha: 1),
            CGColor(red: 0.030, green: 0.032, blue: 0.052, alpha: 1)
        ] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: 0),
                end: CGPoint(x: 0, y: bounds.height),
                options: []
            )
        }
        context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.055))
        context.setLineWidth(0.5)
        let step = max(12, bounds.width / 24)
        var x: CGFloat = step
        while x < bounds.width {
            context.move(to: CGPoint(x: x, y: 0))
            context.addLine(to: CGPoint(x: x, y: bounds.height))
            x += step
        }
        context.strokePath()
    }

    private func drawFullscreenAmbientSpectrum(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        let count = displayLevels.count
        guard width > 0, height > 0, count > 0 else { return }
        let columnWidth = width / CGFloat(count)

        for index in 0..<count {
            let level = CGFloat(displayLevels[index])
            let colorPosition = Float(index) / Float(count - 1)
            let barHeight = max(4, level * height * 0.86)
            let x = CGFloat(index) * columnWidth
            context.setFillColor(
                paletteColor(
                    colorPosition,
                    alpha: 0.035 + level * 0.085,
                    brightness: 0.9
                )
            )
            context.fill(
                CGRect(
                    x: x,
                    y: 0,
                    width: columnWidth + 0.4,
                    height: barHeight
                )
            )
            context.setFillColor(
                paletteColor(
                    colorPosition + 0.16,
                    alpha: 0.018 + level * 0.045,
                    brightness: 0.82
                )
            )
            context.fill(
                CGRect(
                    x: x,
                    y: height - barHeight * 0.72,
                    width: columnWidth + 0.4,
                    height: barHeight * 0.72
                )
            )
        }
    }

    private func drawWallpaperBackground(in context: CGContext) {
        let primary = animatedWallpaperPrimary ?? model.wallpaperPrimary
        let secondary = animatedWallpaperSecondary ?? model.wallpaperSecondary
        let left = mixRGB(primary, RGBColor(red: 0.03, green: 0.04, blue: 0.06), 0.20)
        let center = mixRGB(
            mixRGB(primary, secondary, 0.52),
            RGBColor(red: 0.04, green: 0.025, blue: 0.06),
            0.34
        )
        let right = mixRGB(secondary, RGBColor(red: 0.03, green: 0.025, blue: 0.05), 0.22)
        let gradientColors = [left, center, right].map {
            CGColor(
                colorSpace: Self.deviceRGB,
                components: [CGFloat($0.red), CGFloat($0.green), CGFloat($0.blue), 1]
            )!
        } as CFArray
        if let gradient = CGGradient(
            colorsSpace: Self.deviceRGB,
            colors: gradientColors,
            locations: [0, 0.48, 1]
        ) {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: bounds.midY),
                end: CGPoint(x: bounds.width, y: bounds.midY),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        let progress = CGFloat(
            wallpaperBackdropTransition * wallpaperBackdropTransition
                * (3 - 2 * wallpaperBackdropTransition)
        )

        func drawBackdrop(_ backdrop: CGImage, alpha: CGFloat) {
            guard alpha > 0.001 else { return }
            let sourceAspect = CGFloat(backdrop.width) / CGFloat(backdrop.height)
            let targetAspect = bounds.width / max(bounds.height, 1)
            let drawRect: CGRect
            if sourceAspect > targetAspect {
                let width = bounds.height * sourceAspect
                drawRect = CGRect(
                    x: (bounds.width - width) * 0.5,
                    y: 0,
                    width: width,
                    height: bounds.height
                )
            } else {
                let height = bounds.width / max(sourceAspect, 0.01)
                drawRect = CGRect(
                    x: 0,
                    y: (bounds.height - height) * 0.5,
                    width: bounds.width,
                    height: height
                )
            }
            context.saveGState()
            context.interpolationQuality = .medium
            context.setAlpha(alpha)
            context.draw(backdrop, in: drawRect)
            context.restoreGState()
        }
        if let outgoing = outgoingWallpaperBackdrop,
           outgoing !== displayedWallpaperBackdrop {
            drawBackdrop(outgoing, alpha: 1 - progress)
        }
        if let incoming = displayedWallpaperBackdrop {
            drawBackdrop(incoming, alpha: progress)
        }

        let shadeColors = [
            CGColor(red: 0.04, green: 0.025, blue: 0.07, alpha: 0.26),
            CGColor(red: 0.04, green: 0.025, blue: 0.07, alpha: 0.11),
            CGColor(red: 0.02, green: 0.025, blue: 0.05, alpha: 0.22)
        ] as CFArray
        if let shade = CGGradient(
            colorsSpace: Self.deviceRGB,
            colors: shadeColors,
            locations: [0, 0.45, 1]
        ) {
            context.drawLinearGradient(
                shade,
                start: CGPoint(x: 0, y: 0),
                end: CGPoint(x: 0, y: bounds.height),
                options: []
            )
        }
    }

    private func drawWallpaperVisualization(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        guard width > 0, height > 0 else { return }

        // Floating embers.
        let emberCount = fullscreenMode ? 110 : 28
        for index in 0..<emberCount {
            let xBase = Float(index) * 0.618_033_9
            let x = CGFloat(xBase - floor(xBase)) * width
            let yBase = Float(index) * 0.381_966
            let yPosition = yBase - floor(yBase)
            let vertical = fullscreenMode
                ? 0.09 + yPosition * 0.67
                : 0.14 + yPosition * 0.72
            let pulse = 0.72 + 0.28 * sin(pulsePhase * 1.8 + Float(index) * 1.37)
            let radius = max(
                0.55,
                height * (fullscreenMode ? 0.0022 : 0.012)
                    * CGFloat(pulse)
            )
            context.setFillColor(
                wallpaperColor(
                    Float(index % 100) / 100,
                    alpha: 0.16 + CGFloat(pulse) * 0.20
                )
            )
            context.fillEllipse(
                in: CGRect(
                    x: x - radius,
                    y: CGFloat(vertical) * height - radius,
                    width: radius * 2,
                    height: radius * 2
                )
            )
        }

        // Translucent waveform ribbons.
        let ribbons = fullscreenMode ? 3 : 2
        for ribbon in 0..<ribbons {
            let path = CGMutablePath()
            for sample in 0...80 {
                let progress = Float(sample) / 80
                let spectralIndex = min(
                    Int(progress * Float(displayLevels.count - 1)),
                    displayLevels.count - 1
                )
                let level = displayLevels[spectralIndex]
                let envelope = 0.34 + 0.66 * sin(progress * Float.pi)
                let wave = sin(
                    progress * (15 + Float(ribbon) * 4)
                    + pulsePhase * (1.0 + Float(ribbon) * 0.18)
                    + Float(ribbon) * 1.4
                )
                let base = fullscreenMode
                    ? 0.47 + CGFloat(ribbon) * 0.052
                    : 0.46 + CGFloat(ribbon) * 0.10
                let amplitude = CGFloat(level * envelope) * height
                    * (fullscreenMode ? 0.13 : 0.24)
                let point = CGPoint(
                    x: CGFloat(progress) * width,
                    y: base * height + CGFloat(wave) * amplitude
                )
                if sample == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.addPath(path)
            context.setStrokeColor(
                wallpaperColor(
                    0.18 + Float(ribbon) * 0.3,
                    alpha: fullscreenMode ? 0.16 : 0.28
                )
            )
            context.setLineWidth(max(1, height * (fullscreenMode ? 0.006 : 0.045)))
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()
        }

        drawWallpaperMatrix(in: context)
    }

    private func drawWallpaperMatrix(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        let columns = 48
        let sideInset: CGFloat = fullscreenMode ? 2 : 4
        let gap = fullscreenMode
            ? max(1.5, width / CGFloat(columns) * 0.10)
            : max(2, height * 0.055)
        let cellWidth = max(
            1,
            (width - sideInset * 2 - gap * CGFloat(columns - 1))
                / CGFloat(columns)
        )
        let rows: Int
        let cellHeight: CGFloat
        if fullscreenMode {
            let targetHeight = cellWidth * 0.68
            rows = max(4, Int((height - 4 + gap) / (targetHeight + gap)))
            cellHeight = max(
                1,
                (height - 4 - gap * CGFloat(rows - 1)) / CGFloat(rows)
            )
            context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.055))
            context.setLineWidth(0.7)
            for row in 0...rows {
                let y = 2 + CGFloat(row) * (cellHeight + gap) - gap * 0.5
                context.move(to: CGPoint(x: sideInset, y: y))
                context.addLine(to: CGPoint(x: width - sideInset, y: y))
            }
            context.strokePath()
        } else {
            rows = height < 46 ? 4 : 6
            cellHeight = max(
                1,
                (height - 5 - gap * CGFloat(rows - 1)) / CGFloat(rows)
            )
        }

        for column in 0..<columns {
            let spectralPosition = Float(column) / Float(columns - 1)
                * Float(displayLevels.count - 1)
            let lower = Int(floor(spectralPosition))
            let upper = min(lower + 1, displayLevels.count - 1)
            let blend = spectralPosition - Float(lower)
            let level = displayLevels[lower] * (1 - blend)
                + displayLevels[upper] * blend
            let litRows = min(
                rows,
                max(fullscreenMode ? 1 : 0, Int(round(level * Float(rows))))
            )
            guard litRows > 0 else { continue }
            let x = sideInset + CGFloat(column) * (cellWidth + gap)
            let colorPosition = Float(column) / Float(columns - 1)

            for row in 0..<litRows {
                let heightProgress = Float(row) / Float(max(rows - 1, 1))
                let alpha: CGFloat = fullscreenMode
                    ? 0.58 + CGFloat(heightProgress) * 0.32
                    : 0.48 + CGFloat(heightProgress) * 0.42
                context.setFillColor(
                    wallpaperColor(
                        colorPosition,
                        alpha: alpha,
                        brightness: 0.96 + heightProgress * 0.08
                    )
                )
                let blockRect = CGRect(
                    x: x,
                    y: 2 + CGFloat(row) * (cellHeight + gap),
                    width: cellWidth,
                    height: cellHeight
                )
                context.fill(blockRect)
                if row == litRows - 1 {
                    context.setFillColor(
                        CGColor(red: 1, green: 1, blue: 1, alpha: 0.20)
                    )
                    context.fill(
                        CGRect(
                            x: blockRect.minX,
                            y: blockRect.maxY - max(1.2, cellHeight * 0.07),
                            width: blockRect.width,
                            height: max(1.2, cellHeight * 0.07)
                        )
                    )
                }
            }
        }
    }

    private func drawWave(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        let count = displayLevels.count
        guard width > 0, height > 0, count > 1 else { return }
        let topInset = max(3, height * 0.12)
        let baseline = max(2, height * 0.10)
        let usableHeight = max(1, height - topInset - baseline)
        let points = (0..<count).map { index -> CGPoint in
            let x = CGFloat(index) / CGFloat(count - 1) * width
            let eased = pow(displayLevels[index], 1.08) * 0.94
            return CGPoint(x: x, y: baseline + CGFloat(eased) * usableHeight)
        }

        let line = CGMutablePath()
        line.move(to: CGPoint(x: 0, y: baseline))
        line.addLine(to: points[0])
        for index in 1..<points.count {
            let previous = points[index - 1]
            let current = points[index]
            let midpoint = (previous.x + current.x) * 0.5
            line.addCurve(
                to: current,
                control1: CGPoint(x: midpoint, y: previous.y),
                control2: CGPoint(x: midpoint, y: current.y)
            )
        }
        line.addLine(to: CGPoint(x: width, y: baseline))
        line.closeSubpath()

        context.saveGState()
        context.addPath(line)
        context.clip()
        drawPalette(in: context, rect: bounds, alpha: 0.78, brightness: 0.95)
        context.restoreGState()

        let stroke = CGMutablePath()
        stroke.move(to: points[0])
        for index in 1..<points.count {
            let previous = points[index - 1]
            let current = points[index]
            let midpoint = (previous.x + current.x) * 0.5
            stroke.addCurve(
                to: current,
                control1: CGPoint(x: midpoint, y: previous.y),
                control2: CGPoint(x: midpoint, y: current.y)
            )
        }
        context.addPath(stroke)
        context.setStrokeColor(CGColor(red: 0.82, green: 0.92, blue: 1, alpha: 0.92))
        context.setLineWidth(1.35)
        context.setLineJoin(.round)
        context.strokePath()

        if model.reflection {
            context.saveGState()
            context.setAlpha(0.16)
            context.translateBy(x: 0, y: baseline * 2)
            context.scaleBy(x: 1, y: -0.42)
            context.addPath(line)
            context.clip()
            drawPalette(in: context, rect: bounds, alpha: 1, brightness: 0.9)
            context.restoreGState()
        }
    }

    private func drawBars(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        let count = displayLevels.count
        guard width > 0, height > 0, count > 1 else { return }
        let sideInset = max(4, height * 0.12)
        let gap = max(1.2, width / CGFloat(count) * 0.28)
        let barWidth = max(1, (width - sideInset * 2 - gap * CGFloat(count - 1)) / CGFloat(count))
        let segmentCount = max(4, Int((height - 6) / 5.0))
        let segmentGap = max(1, height * 0.035)
        let segmentHeight = max(1, (height - 5 - segmentGap * CGFloat(segmentCount - 1)) / CGFloat(segmentCount))

        for index in 0..<count {
            let level = displayLevels[index]
            let lit = max(1, Int(round(level * Float(segmentCount))))
            let x = sideInset + CGFloat(index) * (barWidth + gap)
            for segment in 0..<segmentCount {
                let t = Float(index) / Float(count - 1)
                let active = segment < lit
                let alpha: CGFloat = active ? (0.38 + CGFloat(segment) / CGFloat(segmentCount) * 0.62) : 0.075
                context.setFillColor(paletteColor(t, alpha: alpha, brightness: active ? 1.0 : 0.65))
                let y = 2.5 + CGFloat(segment) * (segmentHeight + segmentGap)
                let rect = CGRect(
                    x: x,
                    y: y,
                    width: barWidth,
                    height: segmentHeight
                )
                context.addPath(CGPath(roundedRect: rect, cornerWidth: 1.2, cornerHeight: 1.2, transform: nil))
                context.fillPath()
            }
            if model.showPeaks, displayPeaks[index] > 0.035 {
                let y = min(height - 3, 2.5 + CGFloat(displayPeaks[index]) * CGFloat(height - 5))
                context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.78))
                context.fill(CGRect(x: x, y: y, width: barWidth, height: 1.2))
            }
        }
    }

    private func drawMirror(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        let count = displayLevels.count
        guard width > 0, height > 0, count > 1 else { return }
        let columnGap = max(1.1, width / CGFloat(count) * 0.25)
        let columnWidth = max(1, (width - 6 - columnGap * CGFloat(count - 1)) / CGFloat(count))
        let centerY = height * 0.5
        let halfHeight = height * 0.44
        let segmentHeight = max(1.5, (halfHeight - 1) / 4)
        let half = count / 2

        for column in 0..<count {
            let distance = abs(column - half)
            let spectralIndex = min(count - 1, Int(Float(distance) / Float(half) * Float(count - 1)))
            let level = displayLevels[spectralIndex]
            let lit = max(0, Int(round(level * 4)))
            let x = 3 + CGFloat(column) * (columnWidth + columnGap)
            let t = Float(spectralIndex) / Float(count - 1)
            for segment in 0..<4 {
                let offset = CGFloat(segment) * segmentHeight
                let active = segment < lit
                let alpha: CGFloat = active ? 0.94 : 0.065
                context.setFillColor(paletteColor(t, alpha: alpha))

                let upper = CGRect(
                    x: x,
                    y: centerY + 1.2 + offset,
                    width: columnWidth,
                    height: segmentHeight - 1.15
                )
                context.addPath(CGPath(roundedRect: upper, cornerWidth: 1.2, cornerHeight: 1.2, transform: nil))
                context.fillPath()
                if model.reflection {
                    let lower = CGRect(
                        x: x,
                        y: centerY - 1.2 - offset - segmentHeight + 1.15,
                        width: columnWidth,
                        height: segmentHeight - 1.15
                    )
                    context.setFillColor(paletteColor(t, alpha: alpha * 0.58))
                    context.addPath(CGPath(roundedRect: lower, cornerWidth: 1.2, cornerHeight: 1.2, transform: nil))
                    context.fillPath()
                }
            }
        }

        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.16))
        context.fill(CGRect(x: width * 0.12, y: centerY - 0.5, width: width * 0.76, height: 1))
    }

    private func drawRidges(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        let count = displayLevels.count
        guard width > 0, height > 0, count > 2 else { return }
        let half = count / 2
        let gap = max(1, width / CGFloat(count) * 0.18)
        let barWidth = max(1, (width / 2 - 5 - gap * CGFloat(half - 1)) / CGFloat(half))

        for index in 0..<half {
            let outerBand = min(count - 1, index)
            let innerBand = min(count - 1, half + index)
            let progress = Float(index) / Float(half - 1)
            let leftLevel = displayLevels[innerBand] * (0.44 + progress * 0.62)
            let rightLevel = displayLevels[outerBand] * (0.44 + progress * 0.62)

            drawSegmentedColumn(
                in: context,
                x: 3 + CGFloat(index) * (barWidth + gap),
                width: barWidth,
                level: leftLevel,
                t: Float(innerBand) / Float(count - 1),
                height: height
            )
            drawSegmentedColumn(
                in: context,
                x: width - 3 - barWidth - CGFloat(index) * (barWidth + gap),
                width: barWidth,
                level: rightLevel,
                t: Float(innerBand) / Float(count - 1),
                height: height
            )
        }

        let glow = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [
                paletteColor(0.55, alpha: 0.24),
                paletteColor(0.55, alpha: 0)
            ] as CFArray,
            locations: [0, 1]
        )
        if let glow {
            context.drawRadialGradient(
                glow,
                startCenter: CGPoint(x: width * 0.5, y: 0),
                startRadius: 0,
                endCenter: CGPoint(x: width * 0.5, y: 0),
                endRadius: height * 1.25,
                options: []
            )
        }
    }

    private func drawSegmentedColumn(
        in context: CGContext,
        x: CGFloat,
        width: CGFloat,
        level: Float,
        t: Float,
        height: CGFloat
    ) {
        let segments = max(4, Int((height - 4) / 5))
        let gap = max(1, height * 0.035)
        let segmentHeight = max(1, (height - 5 - gap * CGFloat(segments - 1)) / CGFloat(segments))
        let lit = max(1, Int(round(min(level, 1) * Float(segments))))
        for segment in 0..<segments {
            let active = segment < lit
            let alpha: CGFloat = active ? 0.46 + CGFloat(segment) / CGFloat(segments) * 0.54 : 0.06
            context.setFillColor(paletteColor(t, alpha: alpha, brightness: active ? 1 : 0.7))
            let rect = CGRect(
                x: x,
                y: 2 + CGFloat(segment) * (segmentHeight + gap),
                width: width,
                height: segmentHeight
            )
            context.addPath(CGPath(roundedRect: rect, cornerWidth: 1.2, cornerHeight: 1.2, transform: nil))
            context.fillPath()
        }
    }

    private func drawPulse(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        guard width > 0, height > 0 else { return }
        let center = CGPoint(x: width * 0.5, y: height * 0.5)
        let radius = min(height * (0.16 + CGFloat(displayRMS) * 0.28), height * 0.46)

        context.setStrokeColor(paletteColor(0.52, alpha: 0.92))
        context.setLineWidth(1.8)
        let rect = CGRect(
            x: center.x - radius * 1.8,
            y: center.y - radius * 0.72,
            width: radius * 3.6,
            height: radius * 1.44
        )
        context.strokeEllipse(in: rect)

        for ring in 1...3 {
            let phase = pulsePhase * (0.55 + Float(ring) * 0.08) + Float(ring) * 0.31
            let wobble = CGFloat((sin(phase) + 1) * 0.5)
            let r = radius * (1.68 + CGFloat(ring) * 0.42 + wobble * 0.16)
            let alpha = max(0, 0.28 - CGFloat(ring) * 0.055 + CGFloat(displayRMS) * 0.12)
            context.setStrokeColor(paletteColor(Float(ring) / 3, alpha: alpha))
            context.setLineWidth(1)
            context.strokeEllipse(
                in: CGRect(
                    x: center.x - r * 1.85,
                    y: center.y - r * 0.72,
                    width: r * 3.7,
                    height: r * 1.44
                )
            )
        }

        let count = displayLevels.count
        let halfSpan: CGFloat = fullscreenMode
            ? width * 0.46
            : min(width * 0.38, height * 12)
        let waveform = CGMutablePath()
        for index in 0..<count {
            let x = CGFloat(index) / CGFloat(count - 1) * 2 - 1
            let level = displayLevels[index]
            let wave = sin(Float(index) * 0.72 + pulsePhase * 7.0) * level
            let point = CGPoint(
                x: center.x + CGFloat(x) * halfSpan,
                y: center.y + CGFloat(wave) * height * 0.38
            )
            if index == 0 { waveform.move(to: point) } else { waveform.addLine(to: point) }
        }
        context.setStrokeColor(paletteColor(0.85, alpha: 0.72))
        context.setLineWidth(1.1)
        context.addPath(waveform)
        context.strokePath()

        for side in [-1.0 as CGFloat, 1.0 as CGFloat] {
            for index in 0..<8 {
                let t = Float(index) / 7
                let dotRadius = 1.3 + CGFloat(displayLevels[index + (side < 0 ? 28 : 12)]) * 2.1
                let x = center.x + side * (halfSpan * 0.55 + CGFloat(index) * halfSpan * 0.58 / 7)
                let wavePhase: Float = pulsePhase * 2.2 + Float(index) * 0.9
                let waveOffset: CGFloat = CGFloat(sin(wavePhase)) * height * 0.16
                let y = center.y + waveOffset
                context.setFillColor(paletteColor(t, alpha: 0.26 + CGFloat(displayLevels[index]) * 0.5))
                context.fillEllipse(in: CGRect(
                    x: x - dotRadius,
                    y: y - dotRadius,
                    width: dotRadius * 2,
                    height: dotRadius * 2
                ))
            }
        }
    }

    private func drawMatrix(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        guard width > 0, height > 0 else { return }
        let columns = 48

        if fullscreenMode {
            let sideInset: CGFloat = 2
            let gap = max(1.5, width / CGFloat(columns) * 0.085)
            let cellWidth = max(
                1,
                (width - sideInset * 2 - gap * CGFloat(columns - 1))
                    / CGFloat(columns)
            )
            let targetHeight = cellWidth * 0.62
            let rows = max(
                4,
                Int((height - 4 + gap) / (targetHeight + gap))
            )
            let cellHeight = max(
                1,
                (height - 4 - gap * CGFloat(rows - 1))
                    / CGFloat(rows)
            )

            context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.025))
            context.setLineWidth(0.6)
            for row in 0...rows {
                let y = 2 + CGFloat(row) * (cellHeight + gap) - gap * 0.5
                context.move(to: CGPoint(x: sideInset, y: y))
                context.addLine(to: CGPoint(x: width - sideInset, y: y))
            }
            context.strokePath()

            for column in 0..<columns {
                let spectralPosition = Float(column)
                    / Float(columns - 1)
                    * Float(displayLevels.count - 1)
                let lower = Int(floor(spectralPosition))
                let upper = min(lower + 1, displayLevels.count - 1)
                let blend = spectralPosition - Float(lower)
                let level = displayLevels[lower] * (1 - blend)
                    + displayLevels[upper] * blend
                let litRows = min(
                    rows,
                    max(0, Int(round(level * Float(rows))))
                )
                guard litRows > 0 else { continue }
                let x = sideInset + CGFloat(column) * (cellWidth + gap)
                let t = Float(column) / Float(columns - 1)

                for row in 0..<litRows {
                    let heightProgress = Float(row) / Float(max(rows - 1, 1))
                    let alpha = 0.42 + CGFloat(heightProgress) * 0.54
                    context.setFillColor(
                        paletteColor(
                            t,
                            alpha: alpha,
                            brightness: 0.86 + heightProgress * 0.14
                        )
                    )
                    context.fill(
                        CGRect(
                            x: x,
                            y: 2 + CGFloat(row) * (cellHeight + gap),
                            width: cellWidth,
                            height: cellHeight
                        )
                    )
                }
            }
            return
        }

        let rows = height < 46 ? 4 : 6
        let gap = max(2, height * 0.055)
        let cellWidth = max(1, (width - 8 - gap * CGFloat(columns - 1)) / CGFloat(columns))
        let cellHeight = max(1, (height - 5 - gap * CGFloat(rows - 1)) / CGFloat(rows))

        for column in 0..<columns {
            let spectralPosition = Float(column) / Float(columns - 1) * Float(displayLevels.count - 1)
            let lower = Int(floor(spectralPosition))
            let upper = min(lower + 1, displayLevels.count - 1)
            let blend = spectralPosition - Float(lower)
            let level = displayLevels[lower] * (1 - blend) + displayLevels[upper] * blend
            let litRows = max(1, Int(ceil(level * Float(rows))))
            let x = 4 + CGFloat(column) * (cellWidth + gap)
            let t = Float(column) / Float(columns - 1)

            for row in 0..<rows {
                let active = row < litRows
                let luminance: Float = active
                    ? 0.76 + Float(row) / Float(rows) * 0.24
                    : 0.46
                let alpha: CGFloat = active ? 0.96 : 0.075
                let rect = CGRect(
                    x: x,
                    y: 2.5 + CGFloat(row) * (cellHeight + gap),
                    width: cellWidth,
                    height: cellHeight
                )
                context.setFillColor(
                    paletteColor(t, alpha: alpha, brightness: luminance)
                )
                context.addPath(
                    CGPath(
                        roundedRect: rect,
                        cornerWidth: min(3, cellHeight * 0.28),
                        cornerHeight: min(3, cellHeight * 0.28),
                        transform: nil
                    )
                )
                context.fillPath()
            }
        }
    }

    private func drawRipple(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        guard width > 0, height > 0, displayLevels.count > 2 else { return }
        let centerY = height * 0.5
        let layers = 4
        let verticalScale: CGFloat = touchBarInteractive ? 0.49 : (fullscreenMode ? 0.43 : 0.36)

        for layer in 0..<layers {
            let path = CGMutablePath()
            let layerDepth = Float(layer + 1) / Float(layers)
            let speed: Float = 2.1 + Float(layer) * 0.42
            let spatial: Float = 7.0 + Float(layer) * 2.2
            for sample in 0...64 {
                let progress = Float(sample) / 64
                let spectral = progress * Float(displayLevels.count - 1)
                let index = min(Int(spectral), displayLevels.count - 1)
                let level = displayLevels[index]
                let envelope = 0.38 + 0.62 * sin(progress * Float.pi)
                let wave = sin(progress * spatial + pulsePhase * speed + Float(layer) * 0.83)
                let amplitudeValue = level * envelope * layerDepth
                let amplitude = CGFloat(amplitudeValue) * height * verticalScale
                let point = CGPoint(
                    x: CGFloat(progress) * width,
                    y: centerY + CGFloat(wave) * amplitude
                )
                if sample == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.addPath(path)
            context.setStrokeColor(
                paletteColor(
                    Float(layer) / Float(layers - 1),
                    alpha: 0.96 - CGFloat(layer) * 0.18
                )
            )
            context.setLineWidth(max(1.1, height * (0.045 - CGFloat(layer) * 0.006)))
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()
        }

        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.08))
        context.fill(CGRect(x: width * 0.06, y: centerY - 0.5, width: width * 0.88, height: 1))
    }

    private func drawMeteors(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        let count = displayLevels.count
        guard width > 0, height > 0, count > 1 else { return }
        let columnWidth = width / CGFloat(count)
        let dotSize = max(1.4, min(columnWidth * 0.48, height * 0.11))
        let usableHeight = max(1, height - dotSize - 4)

        for index in 0..<count {
            let level = displayLevels[index]
            let x = (CGFloat(index) + 0.5) * columnWidth - dotSize * 0.5
            let headY = 2 + CGFloat(level) * usableHeight
            let t = Float(index) / Float(count - 1)

            for trail in 0..<7 {
                let trailY = headY - CGFloat(trail) * max(2.5, height * 0.095)
                guard trailY >= 1 else { break }
                let progress = Float(trail) / 7
                let size = dotSize * (1 - CGFloat(progress) * 0.48)
                let alpha = CGFloat(0.72 * (1 - progress * 0.9))
                let rect = CGRect(
                    x: x + (dotSize - size) * 0.5,
                    y: trailY,
                    width: size,
                    height: size
                )
                context.setFillColor(
                    paletteColor(
                        t - progress * 0.08,
                        alpha: alpha,
                        brightness: 1 - progress * 0.22
                    )
                )
                context.fillEllipse(in: rect)
            }

            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.9))
            context.fillEllipse(
                in: CGRect(
                    x: x + dotSize * 0.18,
                    y: headY + dotSize * 0.18,
                    width: dotSize * 0.64,
                    height: dotSize * 0.64
                )
            )
        }
    }

    private func drawPrism(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        guard width > 0, height > 0, displayLevels.count > 2 else { return }
        let centerY = height * 0.5
        let layers = 3

        for layer in 0..<layers {
            let line = CGMutablePath()
            let layerOffset = (CGFloat(layer) - 1) * height * 0.11
            let speed: Float = 1.45 + Float(layer) * 0.38
            for sample in 0...64 {
                let progress = Float(sample) / 64
                let spectral = progress * Float(displayLevels.count - 1)
                let index = min(Int(spectral), displayLevels.count - 1)
                let level = displayLevels[index]
                let envelope = 0.42 + 0.58 * sin(progress * Float.pi)
                let refraction = sin(
                    progress * (5.2 + Float(layer) * 1.7)
                    + pulsePhase * speed
                    + Float(layer) * 1.1
                )
                let vertical = CGFloat(refraction * level * envelope)
                    * height * 0.31
                let point = CGPoint(
                    x: CGFloat(progress) * width,
                    y: centerY + layerOffset + vertical
                )
                if sample == 0 { line.move(to: point) } else { line.addLine(to: point) }
            }

            context.addPath(line)
            context.setStrokeColor(
                paletteColor(
                    Float(layer) / 2,
                    alpha: 0.22 + CGFloat(layer) * 0.10
                )
            )
            context.setLineWidth(max(4, height * (0.20 - CGFloat(layer) * 0.025)))
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()

            context.addPath(line)
            context.setStrokeColor(
                paletteColor(Float(layer) / 2, alpha: 0.92)
            )
            context.setLineWidth(max(1.0, height * 0.038))
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()
        }
    }

    private func drawFlames(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        let count = 48
        guard width > 0, height > 0 else { return }
        let gap = max(1, width / CGFloat(count) * 0.16)
        let flameWidth = max(1.4, (width - 6 - gap * CGFloat(count - 1)) / CGFloat(count))

        for column in 0..<count {
            let spectral = Float(column) / Float(count - 1) * Float(displayLevels.count - 1)
            let lower = Int(spectral)
            let upper = min(lower + 1, displayLevels.count - 1)
            let blend = spectral - Float(lower)
            let level = displayLevels[lower] * (1 - blend) + displayLevels[upper] * blend
            let flicker = 0.82 + 0.18 * sin(pulsePhase * 6.5 + Float(column) * 1.37)
            let flameHeight = max(3, CGFloat(level * flicker) * (height - 3))
            let x = 3 + CGFloat(column) * (flameWidth + gap)
            let sway = CGFloat(sin(pulsePhase * 4.7 + Float(column) * 0.91)) * flameWidth * 0.32

            let flame = CGMutablePath()
            flame.move(to: CGPoint(x: x, y: 2))
            flame.addCurve(
                to: CGPoint(x: x + flameWidth * 0.5 + sway, y: 2 + flameHeight),
                control1: CGPoint(x: x - flameWidth * 0.12, y: 2 + flameHeight * 0.42),
                control2: CGPoint(x: x + flameWidth * 0.34 + sway, y: 2 + flameHeight * 0.76)
            )
            flame.addCurve(
                to: CGPoint(x: x + flameWidth, y: 2),
                control1: CGPoint(x: x + flameWidth * 0.7 + sway, y: 2 + flameHeight * 0.68),
                control2: CGPoint(x: x + flameWidth * 1.10, y: 2 + flameHeight * 0.36)
            )
            flame.closeSubpath()

            let t = Float(column) / Float(count - 1)
            context.addPath(flame)
            context.setFillColor(
                paletteColor(t, alpha: 0.82, brightness: 0.92)
            )
            context.fillPath()

            let core = CGRect(
                x: x + flameWidth * 0.27 + sway * 0.35,
                y: 2 + flameHeight * 0.08,
                width: flameWidth * 0.46,
                height: flameHeight * 0.48
            )
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.44))
            context.fillEllipse(in: core)
        }
    }

    private func drawFireworks(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        guard width > 0, height > 0 else { return }

        // Floating audio embers keep the scene alive between the main bursts.
        for index in 0..<24 {
            let spectral = Float(index) / 23 * Float(displayLevels.count - 1)
            let level = displayLevels[Int(spectral)]
            let x = (CGFloat(index) + 0.5) / 24 * width
            let twinkle = CGFloat(0.5 + 0.5 * sin(pulsePhase * 3.2 + Float(index) * 1.7))
            let y = height * (0.16 + CGFloat(level) * 0.66 + twinkle * 0.05)
            let emberSize: CGFloat = fullscreenMode ? 0.004 : 0.016
            let radius = max(0.55, height * emberSize * (0.5 + twinkle * 0.8))
            context.setFillColor(
                paletteColor(
                    Float(index) / 23,
                    alpha: 0.18 + CGFloat(level) * 0.42,
                    brightness: 0.95
                )
            )
            context.fillEllipse(
                in: CGRect(
                    x: x - radius,
                    y: y - radius,
                    width: radius * 2,
                    height: radius * 2
                )
            )
        }

        context.saveGState()
        context.setLineCap(.round)
        for spark in fireworkSparks {
            let progress = min(max(spark.age / spark.life, 0), 1)
            let remaining = 1 - progress
            let alpha = CGFloat(pow(remaining, 1.35))
            guard alpha > 0.015 else { continue }

            let head = CGPoint(
                x: CGFloat(spark.x) * width,
                y: CGFloat(spark.y) * height
            )
            let tail = CGPoint(
                x: CGFloat(spark.x - spark.vx * 0.085) * width,
                y: CGFloat(spark.y - spark.vy * 0.085) * height
            )
            let trail = CGMutablePath()
            trail.move(to: tail)
            trail.addLine(to: head)
            context.addPath(trail)
            context.setStrokeColor(
                paletteColor(
                    spark.color,
                    alpha: alpha * 0.86,
                    brightness: 1 - progress * 0.18
                )
            )
            let trailScale: CGFloat = fullscreenMode ? 0.012 : 0.045
            context.setLineWidth(max(1, height * trailScale * CGFloat(spark.size)))
            context.strokePath()

            let sparkScale = CGFloat(0.5 + remaining * 0.5)
            let particleScale: CGFloat = fullscreenMode ? 0.011 : 0.044
            let radius = max(
                0.75,
                height * particleScale * CGFloat(spark.size) * sparkScale
            )
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: alpha * 0.94))
            context.fillEllipse(
                in: CGRect(
                    x: head.x - radius,
                    y: head.y - radius,
                    width: radius * 2,
                    height: radius * 2
                )
            )
        }
        context.restoreGState()

        // A low energy line makes the source of each launch visually readable.
        let glowColors = [
            paletteColor(0.15, alpha: 0.18 + CGFloat(displayBass) * 0.22),
            paletteColor(0.55, alpha: 0)
        ] as CFArray
        if let glow = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: glowColors,
            locations: [0, 1]
        ) {
            context.drawLinearGradient(
                glow,
                start: CGPoint(x: 0, y: 0),
                end: CGPoint(x: 0, y: height * 0.34),
                options: []
            )
        }
    }

    private func drawEchoes(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        guard width > 0, height > 0 else { return }
        context.saveGState()
        context.setLineCap(.round)
        for ring in echoRings {
            let activeAge = ring.age - ring.delay
            guard activeAge >= 0, activeAge <= ring.life else { continue }
            let progress = activeAge / ring.life
            let eased = 1 - pow(1 - progress, 2.65)
            let radius = CGFloat(ring.maxRadius * eased) * height
                * (fullscreenMode ? 0.22 : 1)
            guard radius > 0.4 else { continue }
            let horizontalRadius = min(
                width * (fullscreenMode ? 0.18 : 0.25),
                radius * (fullscreenMode ? 1.16 : 1.72)
            )
            let verticalRadius = min(
                height * (fullscreenMode ? 0.18 : 0.47),
                radius * (fullscreenMode ? 0.68 : 0.58)
            )
            let alpha = CGFloat(pow(1 - progress, 1.18))
            let rect = CGRect(
                x: CGFloat(ring.centerX) * width - horizontalRadius,
                y: CGFloat(ring.centerY) * height - verticalRadius,
                width: horizontalRadius * 2,
                height: verticalRadius * 2
            )

            context.setStrokeColor(
                paletteColor(
                    ring.color,
                    alpha: alpha * 0.94,
                    brightness: 1 - progress * 0.16
                )
            )
            let baseLineScale: CGFloat = fullscreenMode ? 0.008 : 0.055
            let widthProgress = baseLineScale * CGFloat(1 - progress * 0.58)
            context.setLineWidth(max(0.9, height * widthProgress))
            context.strokeEllipse(in: rect)

            if activeAge < 0.18 {
                let flash = 1 - activeAge / 0.18
                let flashScale: CGFloat = fullscreenMode ? 0.022 : 0.08
                let flashRadius = max(1.5, height * flashScale * CGFloat(flash))
                context.setFillColor(
                    CGColor(red: 1, green: 1, blue: 1, alpha: CGFloat(flash) * 0.88)
                )
                context.fillEllipse(
                    in: CGRect(
                        x: CGFloat(ring.centerX) * width - flashRadius,
                        y: CGFloat(ring.centerY) * height - flashRadius * 0.55,
                        width: flashRadius * 2,
                        height: flashRadius * 1.1
                    )
                )
            }
        }
        context.restoreGState()
    }

    private func drawAuroraCurtain(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        guard width > 0, height > 0, displayLevels.count > 2 else { return }
        let curtainCount = fullscreenMode ? 7 : 4

        for curtain in 0..<curtainCount {
            let depth = Float(curtain + 1) / Float(curtainCount)
            let top = CGMutablePath()
            let curtainFill = CGMutablePath()
            let verticalBase = height * (
                fullscreenMode
                    ? 0.08 + CGFloat(curtain) * 0.075
                    : 0.10 + CGFloat(curtain) * 0.085
            )

            for sample in 0...72 {
                let progress = Float(sample) / 72
                let spectral = progress * Float(displayLevels.count - 1)
                let index = min(Int(spectral), displayLevels.count - 1)
                let level = displayLevels[index]
                let primary = sin(
                    progress * (7.0 + Float(curtain) * 1.4)
                    + pulsePhase * (1.2 + Float(curtain) * 0.08)
                    + Float(curtain) * 0.83
                )
                let secondary = cos(
                    progress * (3.0 + depth * 3.5)
                    - pulsePhase * 0.72
                    + Float(curtain) * 0.47
                )
                let drop = (CGFloat(primary) * 0.72 + CGFloat(secondary) * 0.28)
                    * CGFloat(level)
                    * height
                    * 0.29
                let point = CGPoint(
                    x: CGFloat(progress) * width,
                    y: verticalBase + max(0, drop)
                )
                if sample == 0 {
                    top.move(to: point)
                    curtainFill.move(to: CGPoint(x: point.x, y: height + 1))
                    curtainFill.addLine(to: point)
                } else {
                    top.addLine(to: point)
                    curtainFill.addLine(to: point)
                }
            }
            curtainFill.addLine(to: CGPoint(x: width, y: height + 1))
            curtainFill.closeSubpath()

            let colorPosition = Float(curtain) / Float(curtainCount - 1)
            context.addPath(curtainFill)
            context.setFillColor(
                paletteColor(
                    colorPosition,
                    alpha: fullscreenMode ? 0.075 : 0.11,
                    brightness: 0.92
                )
            )
            context.fillPath()

            context.addPath(top)
            context.setStrokeColor(
                paletteColor(
                    colorPosition,
                    alpha: 0.35 + CGFloat(depth) * 0.48
                )
            )
            context.setLineWidth(max(1, height * 0.022))
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()
        }
    }

    private func drawVortex(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        guard width > 0, height > 0 else { return }
        let center = CGPoint(x: width * 0.5, y: height * 0.5)
        let arms = fullscreenMode ? 7 : 5
        let starsPerArm = fullscreenMode ? 42 : 28
        let horizontalRadius = width * (fullscreenMode ? 0.46 : 0.48)
        let verticalRadius = height * (fullscreenMode ? 0.43 : 0.46)

        context.setFillColor(
            paletteColor(0.55, alpha: 0.09 + CGFloat(displayRMS) * 0.10)
        )
        context.fillEllipse(
            in: CGRect(
                x: center.x - height * 0.08,
                y: center.y - height * 0.08,
                width: height * 0.16,
                height: height * 0.16
            )
        )

        for arm in 0..<arms {
            for star in 0..<starsPerArm {
                let progress = Float(star) / Float(starsPerArm - 1)
                let spectral = progress * Float(displayLevels.count - 1)
                let spectralIndex = min(Int(spectral), displayLevels.count - 1)
                let level = displayLevels[spectralIndex]
                let armOffset = Float(arm) / Float(arms) * Float.pi * 2
                let angularSpeed = pulsePhase * (0.24 + (1 - progress) * 0.48)
                let angle = armOffset
                    + progress * 7.4
                    + angularSpeed
                    + Float(star) * 0.015
                let spiralingRadius = (0.07 + progress * 0.93)
                    * (0.78 + level * 0.28)
                let x = center.x
                    + CGFloat(cos(angle) * spiralingRadius) * horizontalRadius
                let y = center.y
                    + CGFloat(sin(angle) * spiralingRadius) * verticalRadius
                let starSize = max(
                    0.55,
                    height * (fullscreenMode ? 0.009 : 0.012)
                        * (0.55 + CGFloat(level) * 1.25)
                )
                let alpha = (0.18 + CGFloat(level) * 0.76)
                    * (1 - CGFloat(progress) * 0.46)
                let color = (Float(arm) / Float(arms)
                    + progress * 0.52
                    + palettePhase * 0.15)
                    .truncatingRemainder(dividingBy: 1)
                context.setFillColor(
                    paletteColor(color, alpha: alpha)
                )
                context.fillEllipse(
                    in: CGRect(
                        x: x - starSize,
                        y: y - starSize,
                        width: starSize * 2,
                        height: starSize * 2
                    )
                )
            }
        }
    }

    private func drawHelix(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        guard width > 0, height > 0, displayLevels.count > 2 else { return }
        let centerY = height * 0.5
        let turns: Float = fullscreenMode ? 9 : 6
        let amplitudeScale: CGFloat = fullscreenMode ? 0.39 : 0.43
        var strandPoints = [
            [CGPoint](repeating: .zero, count: 73),
            [CGPoint](repeating: .zero, count: 73)
        ]

        for strand in 0..<2 {
            for sample in 0...72 {
                let progress = Float(sample) / 72
                let spectral = progress * Float(displayLevels.count - 1)
                let index = min(Int(spectral), displayLevels.count - 1)
                let level = displayLevels[index]
                let envelope = 0.42 + 0.58 * sin(progress * Float.pi)
                let phase = progress * turns * Float.pi * 2
                    + pulsePhase * 1.45
                    + Float(strand) * Float.pi
                let amplitude = CGFloat(level * envelope) * height * amplitudeScale
                let driftPhase: Float = progress * Float.pi * 3 + pulsePhase * 0.7
                let driftValue = sin(driftPhase)
                let drift = CGFloat(driftValue) * height * 0.055
                strandPoints[strand][sample] = CGPoint(
                    x: CGFloat(progress) * width,
                    y: centerY + CGFloat(drift) + CGFloat(sin(phase)) * amplitude
                )
            }
        }

        for sample in stride(from: 2, through: 70, by: 3) {
            let first = strandPoints[0][sample]
            let second = strandPoints[1][sample]
            let levelIndex = min(
                Int(Float(sample) / 72 * Float(displayLevels.count - 1)),
                displayLevels.count - 1
            )
            let level = displayLevels[levelIndex]
            let rung = CGMutablePath()
            rung.move(to: first)
            rung.addLine(to: second)
            context.addPath(rung)
            context.setStrokeColor(
                paletteColor(
                    Float(sample) / 72,
                    alpha: 0.10 + CGFloat(level) * 0.34
                )
            )
            context.setLineWidth(max(0.7, height * 0.012))
            context.strokePath()
        }

        for strand in 0..<2 {
            let path = CGMutablePath()
            path.move(to: strandPoints[strand][0])
            for point in strandPoints[strand].dropFirst() {
                path.addLine(to: point)
            }
            context.addPath(path)
            context.setStrokeColor(
                paletteColor(strand == 0 ? 0.15 : 0.72, alpha: 0.94)
            )
            context.setLineWidth(max(1.2, height * 0.035))
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()
        }
    }

    private func drawTouchBarLyric(in context: CGContext) {
        let width = bounds.width
        let height = bounds.height
        guard width > 180, height > 20 else { return }

        let availableWidth = width - 52
        let progress = touchBarLyricTransition
        let eased = 1 - pow(1 - progress, 3)
        let fillColor = lyricTextColor()

        if let outgoing = outgoingTouchBarLyric {
            let line = makeLyricLine(
                outgoing,
                maxWidth: availableWidth,
                fillColor: fillColor
            )
            drawLyricLine(
                line,
                in: context,
                rect: bounds,
                alpha: CGFloat(1 - progress) * 0.88,
                verticalOffset: CGFloat(progress) * 4
            )
        }
        if let displayed = displayedTouchBarLyric {
            let line: CTLine
            if cachedTouchBarLyricText == displayed,
               let cachedTouchBarLyricLine {
                line = cachedTouchBarLyricLine
            } else {
                line = makeLyricLine(
                    displayed,
                    maxWidth: availableWidth,
                    fillColor: fillColor
                )
                cachedTouchBarLyricText = displayed
                cachedTouchBarLyricLine = line
            }
            drawLyricLine(
                line,
                in: context,
                rect: bounds,
                alpha: CGFloat(eased),
                verticalOffset: -CGFloat(1 - eased) * 4
            )
        }
    }

    private func lyricTextColor() -> RGBColor {
        let primary = animatedWallpaperPrimary ?? model.wallpaperPrimary
        let secondary = animatedWallpaperSecondary ?? model.wallpaperSecondary
        let themeColor = mixRGB(primary, secondary, 0.46)
        return mixRGB(
            themeColor,
            RGBColor(red: 1, green: 0.97, blue: 0.94),
            0.80
        )
    }

    private func makeLyricLine(
        _ text: String,
        maxWidth: CGFloat,
        fillColor: RGBColor
    ) -> CTLine {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .semibold),
            NSAttributedString.Key(
                rawValue: kCTForegroundColorAttributeName as String
            ): CGColor(
                colorSpace: Self.deviceRGB,
                components: [
                    CGFloat(fillColor.red),
                    CGFloat(fillColor.green),
                    CGFloat(fillColor.blue),
                    1
                ]
            )!,
        ]
        let source = NSAttributedString(string: text, attributes: attributes)
        let line = CTLineCreateWithAttributedString(source)
        let lineWidth = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        guard lineWidth > maxWidth else { return line }

        let token = CTLineCreateWithAttributedString(
            NSAttributedString(string: "…", attributes: attributes)
        )
        return CTLineCreateTruncatedLine(
            line,
            Double(maxWidth),
            .end,
            token
        ) ?? line
    }

    private func drawLyricLine(
        _ line: CTLine,
        in context: CGContext,
        rect: CGRect,
        alpha: CGFloat,
        verticalOffset: CGFloat
    ) {
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let width = CGFloat(
            CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        )
        let x = rect.midX - width * 0.5
        let baseline = rect.midY - (ascent - descent) * 0.5 + verticalOffset
        context.saveGState()
        context.setAlpha(alpha)
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: x, y: baseline)
        CTLineDraw(line, context)
        context.restoreGState()
    }

    private func drawGlassHighlight(in context: CGContext) {
        let colors = [
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.07),
            CGColor(red: 1, green: 1, blue: 1, alpha: 0)
        ] as CFArray
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors,
            locations: [0, 1]
        ) else { return }
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: 0, y: bounds.height),
            end: CGPoint(x: 0, y: bounds.height * 0.42),
            options: []
        )
    }

    private func drawPalette(
        in context: CGContext,
        rect: CGRect,
        alpha: CGFloat,
        brightness: Float
    ) {
        let stops = 18
        var colors: [CGColor] = []
        var locations: [CGFloat] = []
        for index in 0..<stops {
            let t = Float(index) / Float(stops - 1)
            colors.append(paletteColor(t, alpha: alpha, brightness: brightness))
            locations.append(CGFloat(t))
        }
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors as CFArray,
            locations: locations
        ) else { return }
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.minX, y: rect.midY),
            end: CGPoint(x: rect.maxX, y: rect.midY),
            options: []
        )
    }

    private func paletteColor(
        _ t: Float,
        alpha: CGFloat = 1,
        brightness: Float = 1
    ) -> CGColor {
        let wrapped = (t + palettePhase).truncatingRemainder(dividingBy: 1)
        let positive = wrapped < 0 ? wrapped + 1 : wrapped
        let rgb = model.paletteColor(at: positive)
        return CGColor(
            colorSpace: Self.deviceRGB,
            components: [
                CGFloat(min(rgb.red * brightness, 1)),
                CGFloat(min(rgb.green * brightness, 1)),
                CGFloat(min(rgb.blue * brightness, 1)),
                alpha
            ]
        )!
    }

    private func mixRGB(
        _ first: RGBColor,
        _ second: RGBColor,
        _ amount: Float
    ) -> RGBColor {
        let value = min(max(amount, 0), 1)
        return RGBColor(
            red: first.red + (second.red - first.red) * value,
            green: first.green + (second.green - first.green) * value,
            blue: first.blue + (second.blue - first.blue) * value
        )
    }

    private func wallpaperColor(
        _ t: Float,
        alpha: CGFloat = 1,
        brightness: Float = 1
    ) -> CGColor {
        if model.palette != .cover {
            return paletteColor(t, alpha: alpha, brightness: brightness)
        }
        let primary = animatedWallpaperPrimary ?? model.wallpaperPrimary
        let secondary = animatedWallpaperSecondary ?? model.wallpaperSecondary
        let stops: [RGBColor] = [
            mixRGB(primary, RGBColor(red: 1, green: 1, blue: 1), 0.14),
            primary,
            mixRGB(primary, secondary, 0.50),
            secondary,
            mixRGB(secondary, RGBColor(red: 1, green: 0.96, blue: 0.98), 0.12)
        ]
        let position = min(max(t, 0), 1) * Float(stops.count - 1)
        let lower = Int(floor(position))
        let upper = min(lower + 1, stops.count - 1)
        let color = mixRGB(
            stops[lower],
            stops[upper],
            position - Float(lower)
        )
        return CGColor(
            colorSpace: Self.deviceRGB,
            components: [
                CGFloat(min(color.red * brightness, 1)),
                CGFloat(min(color.green * brightness, 1)),
                CGFloat(min(color.blue * brightness, 1)),
                alpha
            ]
        )!
    }
}

private struct FireworkSpark {
    var x: Float
    var y: Float
    var vx: Float
    var vy: Float
    var age: Float
    let life: Float
    let color: Float
    let size: Float
}

private struct AudioEchoRing {
    let centerX: Float
    let centerY: Float
    var age: Float
    let delay: Float
    let life: Float
    let maxRadius: Float
    let color: Float
}
