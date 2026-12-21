import AppKit
import Combine
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published var style: VisualStyle {
        didSet { defaults.set(style.rawValue, forKey: Keys.style) }
    }
    @Published var palette: ColorPalette {
        didSet { defaults.set(palette.rawValue, forKey: Keys.palette) }
    }
    @Published var customStart: Color {
        didSet { saveColor(customStart, key: Keys.customStart) }
    }
    @Published var customEnd: Color {
        didSet { saveColor(customEnd, key: Keys.customEnd) }
    }
    @Published var sensitivity: Double {
        didSet { defaults.set(sensitivity, forKey: Keys.sensitivity) }
    }
    @Published var smoothing: Double {
        didSet { defaults.set(smoothing, forKey: Keys.smoothing) }
    }
    @Published var showPeaks: Bool {
        didSet { defaults.set(showPeaks, forKey: Keys.showPeaks) }
    }
    @Published var reflection: Bool {
        didSet { defaults.set(reflection, forKey: Keys.reflection) }
    }
    @Published var animateColors: Bool {
        didSet { defaults.set(animateColors, forKey: Keys.animateColors) }
    }
    @Published var beatBoost: Bool {
        didSet { defaults.set(beatBoost, forKey: Keys.beatBoost) }
    }
    @Published var showTouchBarLyrics: Bool {
        didSet {
            defaults.set(showTouchBarLyrics, forKey: Keys.showTouchBarLyrics)
            lyricCoordinator?.setLyricsEnabled(showTouchBarLyrics)
        }
    }
    @Published var backgroundEnabled: Bool {
        didSet { defaults.set(backgroundEnabled, forKey: Keys.backgroundEnabled) }
    }
    @Published var backgroundMode: BackgroundMode {
        didSet {
            defaults.set(backgroundMode.rawValue, forKey: Keys.backgroundMode)
            lyricCoordinator?.setBackgroundMode(backgroundMode)
        }
    }
    @Published var capturePhase: CapturePhase = .idle
    @Published var demoMode: Bool = false

    let audioState = AudioVisualState()
    let touchBarLyricState = TouchBarLyricState()
    @Published private(set) var wallpaperPrimary = ArtworkTheme.initialRandom.primaryRGB
    @Published private(set) var wallpaperSecondary = ArtworkTheme.initialRandom.secondaryRGB
    private(set) var wallpaperBackdrop: CGImage?
    private let defaults = UserDefaults.standard
    private var capture: SystemAudioCapturing?
    private var demoTimer: Timer?
    private var demoStart = Date()
    private var lyricCoordinator: TouchBarLyricsCoordinator?

    init() {
        let savedStyle = defaults.string(forKey: Keys.style).flatMap(VisualStyle.init(rawValue:))
        let resolvedStyle = savedStyle ?? .wave
        let savedPalette = defaults.string(forKey: Keys.palette).flatMap(ColorPalette.init(rawValue:))
        style = resolvedStyle
        palette = savedPalette ?? .rainbow
        customStart = Self.loadColor(key: Keys.customStart)?.color
            ?? Color(red: 0.10, green: 0.88, blue: 0.82)
        customEnd = Self.loadColor(key: Keys.customEnd)?.color
            ?? Color(red: 0.98, green: 0.25, blue: 0.64)
        sensitivity = defaults.object(forKey: Keys.sensitivity) as? Double ?? 1.15
        smoothing = defaults.object(forKey: Keys.smoothing) as? Double ?? 0.58
        showPeaks = defaults.object(forKey: Keys.showPeaks) as? Bool ?? true
        reflection = defaults.object(forKey: Keys.reflection) as? Bool ?? true
        animateColors = defaults.object(forKey: Keys.animateColors) as? Bool ?? false
        beatBoost = defaults.object(forKey: Keys.beatBoost) as? Bool ?? true
        showTouchBarLyrics = defaults.object(forKey: Keys.showTouchBarLyrics) as? Bool ?? false
        backgroundEnabled = defaults.object(forKey: Keys.backgroundEnabled) as? Bool
            ?? (resolvedStyle == .wallpaper)
        backgroundMode = defaults.string(forKey: Keys.backgroundMode)
            .flatMap(BackgroundMode.init(rawValue:)) ?? .cover

        let coordinator = TouchBarLyricsCoordinator(state: touchBarLyricState)
        lyricCoordinator = coordinator
        coordinator.onThemeChange = { [weak self] theme in
            self?.updateWallpaperTheme(theme)
        }
        coordinator.start()
        coordinator.setLyricsEnabled(showTouchBarLyrics)
        coordinator.setBackgroundMode(backgroundMode)

        let phaseHandler: (CapturePhase) -> Void = { [weak self] phase in
            DispatchQueue.main.async {
                self?.capturePhase = phase
            }
        }
        if #available(macOS 14.2, *) {
            // Pure system-output tap. It has no microphone stream or voice-processing path.
            capture = ProcessTapAudioCapture(
                state: audioState,
                onPhaseChange: phaseHandler
            )
        } else {
            capture = SystemAudioCapture(
                state: audioState,
                onPhaseChange: phaseHandler
            )
        }
    }

    func startCapture() {
        demoMode = false
        stopDemo()
        capture?.start()
    }

    func stopCapture() {
        capture?.stop()
        capturePhase = .idle
    }

    func toggleListening() {
        switch capturePhase {
        case .requestingPermission, .listening:
            stopCapture()
        case .idle, .permissionNeeded, .failed:
            startCapture()
        }
    }

    func setDemoMode(_ enabled: Bool) {
        demoMode = enabled
        if enabled {
            capture?.stop()
            capturePhase = .idle
            startDemo()
        } else {
            stopDemo()
            audioState.reset()
        }
    }

    func cycleStyle() {
        let all = VisualStyle.allCases
        let index = all.firstIndex(of: style) ?? 0
        style = all[(index + 1) % all.count]
    }

    func cyclePalette() {
        let all = ColorPalette.allCases
        let index = all.firstIndex(of: palette) ?? 0
        palette = all[(index + 1) % all.count]
    }

    func performPlaybackCommand(_ command: NowPlayingControlCommand) {
        lyricCoordinator?.perform(command)
    }

    func openScreenRecordingSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    func paletteColor(at t: Float) -> RGBColor {
        if palette == .cover {
            let start = wallpaperPrimary
            let end = wallpaperSecondary
            return RGBColor(
                red: start.red + (end.red - start.red) * t,
                green: start.green + (end.green - start.green) * t,
                blue: start.blue + (end.blue - start.blue) * t
            )
        }
        if palette == .custom {
            let start = Self.rgb(from: customStart)
            let end = Self.rgb(from: customEnd)
            return RGBColor(
                red: start.red + (end.red - start.red) * t,
                green: start.green + (end.green - start.green) * t,
                blue: start.blue + (end.blue - start.blue) * t
            )
        }
        return palette.color(at: t)
    }

    func updateWallpaperTheme(_ theme: ArtworkTheme) {
        wallpaperPrimary = theme.primaryRGB
        wallpaperSecondary = theme.secondaryRGB
        wallpaperBackdrop = theme.wallpaperImage
    }

    private func startDemo() {
        stopDemo()
        demoStart = Date()
        demoTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.emitDemoFrame()
            }
        }
        if let demoTimer {
            RunLoop.main.add(demoTimer, forMode: .common)
        }
    }

    private func stopDemo() {
        demoTimer?.invalidate()
        demoTimer = nil
    }

    private func emitDemoFrame() {
        let time = Float(Date().timeIntervalSince(demoStart))
        let count = SpectrumAnalyzer.bandCount
        var levels = [Float](repeating: 0, count: count)
        let pulse = 0.5 + 0.5 * sin(time * 2.25)
        let firstPeak = 0.19 + 0.08 * sin(time * 0.71)
        let secondPeak = 0.62 + 0.11 * cos(time * 0.53)

        for index in 0..<count {
            let x = Float(index) / Float(count - 1)
            let bassPeak = exp(-pow((x - firstPeak) / 0.12, 2)) * (0.60 + 0.34 * pulse)
            let vocalPeak = exp(-pow((x - secondPeak) / 0.15, 2))
                * (0.42 + 0.38 * (0.5 + 0.5 * sin(time * 3.1 + x * 5)))
            let shimmer = 0.09 + 0.08 * sin(time * 5.7 + x * 28)
            let noise = 0.035 * sin(time * 13.0 + Float(index) * 2.43)
            levels[index] = min(max(bassPeak + vocalPeak + shimmer + noise, 0.025), 1)
        }

        let rms = 0.42 + 0.34 * pulse
        let frame = SpectrumFrame(
            levels: levels,
            rms: rms,
            bass: levels[0..<8].reduce(0, +) / 8,
            mid: levels[8..<26].reduce(0, +) / 18,
            treble: levels[26..<count].reduce(0, +) / Float(count - 26),
            isActive: true
        )
        audioState.update(frame)
    }

    private func saveColor(_ color: Color, key: String) {
        let rgb = Self.rgb(from: color)
        defaults.set([rgb.red, rgb.green, rgb.blue], forKey: key)
    }

    private static func loadColor(key: String) -> RGBColor? {
        guard let values = UserDefaults.standard.array(forKey: key) as? [Double],
              values.count == 3 else { return nil }
        return RGBColor(
            red: Float(values[0]),
            green: Float(values[1]),
            blue: Float(values[2])
        )
    }

    private static func rgb(from color: Color) -> RGBColor {
        let nsColor = NSColor(color).usingColorSpace(.sRGB) ?? .white
        return RGBColor(
            red: Float(nsColor.redComponent),
            green: Float(nsColor.greenComponent),
            blue: Float(nsColor.blueComponent)
        )
    }

    private enum Keys {
        static let style = "visual.style"
        static let palette = "visual.palette"
        static let customStart = "visual.customStart"
        static let customEnd = "visual.customEnd"
        static let sensitivity = "visual.sensitivity"
        static let smoothing = "visual.smoothing"
        static let showPeaks = "visual.showPeaks"
        static let reflection = "visual.reflection"
        static let animateColors = "visual.animateColors"
        static let beatBoost = "visual.beatBoost"
        static let showTouchBarLyrics = "visual.showTouchBarLyrics"
        static let backgroundEnabled = "visual.backgroundEnabled"
        static let backgroundMode = "visual.backgroundMode"
    }
}
