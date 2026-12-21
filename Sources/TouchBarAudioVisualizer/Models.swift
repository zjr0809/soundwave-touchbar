import SwiftUI

enum VisualStyle: String, CaseIterable, Identifiable {
    case wave
    case bars
    case mirror
    case ridges
    case pulse
    case matrix
    case ripple
    case meteors
    case prism
    case flame
    case fireworks
    case echoes
    case auroraCurtain
    case vortex
    case helix
    case wallpaper

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wave: return "声浪"
        case .bars: return "LED 柱"
        case .mirror: return "中心对称"
        case .ridges: return "双峰"
        case .pulse: return "脉冲"
        case .matrix: return "音块矩阵"
        case .ripple: return "液态声波"
        case .meteors: return "流星频谱"
        case .prism: return "棱镜光带"
        case .flame: return "赛博火焰"
        case .fireworks: return "音域烟花"
        case .echoes: return "回响涟漪"
        case .auroraCurtain: return "极光帘幕"
        case .vortex: return "星河漩涡"
        case .helix: return "声波双螺旋"
        case .wallpaper: return "壁纸回响"
        }
    }

    var symbol: String {
        switch self {
        case .wave: return "waveform.path"
        case .bars: return "chart.bar.fill"
        case .mirror: return "arrow.left.and.right"
        case .ridges: return "mountain.2.fill"
        case .pulse: return "circle.hexagongrid.fill"
        case .matrix: return "square.grid.3x3.fill"
        case .ripple: return "water.waves"
        case .meteors: return "sparkles"
        case .prism: return "triangle.lefthalf.filled"
        case .flame: return "flame.fill"
        case .fireworks: return "burst.fill"
        case .echoes: return "circle.circle.fill"
        case .auroraCurtain: return "curtains.closed"
        case .vortex: return "hurricane"
        case .helix: return "figure.wave"
        case .wallpaper: return "photo.fill.on.rectangle.fill"
        }
    }

    var shortDescription: String {
        switch self {
        case .wave: return "低频到高频，从左向右流动的平滑声浪"
        case .bars: return "低频到高频，一格一格向上跳动"
        case .mirror: return "低频居中，向左右两侧镜面扩散"
        case .ridges: return "左右两侧为基准，双声部向中间起伏"
        case .pulse: return "能量环与波形围绕中心随节拍呼吸"
        case .matrix: return "多行发光音块，以矩阵方式整体起伏"
        case .ripple: return "四层液态声波交错流动，随频谱连续起伏"
        case .meteors: return "每个频段化作带拖尾的流星，逐格冲高"
        case .prism: return "三层透视光带像频谱棱镜一样交错折射"
        case .flame: return "低频驱动跳动的赛博火焰，随节拍向上窜升"
        case .fireworks: return "每个低音节拍都炸开一朵带重力与拖尾的烟花"
        case .echoes: return "鼓点从不同位置扩散多层涟漪，像声音落入水面"
        case .auroraCurtain: return "多层极光帘幕从画面上方垂落，随频谱摇曳"
        case .vortex: return "彩色星尘围绕中心旋转，汇成具有纵深的音频漩涡"
        case .helix: return "两条声波链相互缠绕，横向传播并随音乐扩张"
        case .wallpaper: return "模糊专辑色彩壁纸，上面叠加横向音块矩阵与音频光带"
        }
    }
}

enum BackgroundMode: String, CaseIterable, Identifiable {
    case cover
    case random

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cover: return "封面取色"
        case .random: return "随机颜色"
        }
    }
}

enum ColorPalette: String, CaseIterable, Identifiable {
    case rainbow
    case sunset
    case ocean
    case neon
    case ice
    case aurora
    case cyber
    case sakura
    case ember
    case galaxy
    case candy
    case cover
    case mono
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rainbow: return "彩虹"
        case .sunset: return "落日"
        case .ocean: return "海洋"
        case .neon: return "霓虹"
        case .ice: return "冰川"
        case .aurora: return "极光"
        case .cyber: return "赛博"
        case .sakura: return "樱花"
        case .ember: return "熔岩"
        case .galaxy: return "星河"
        case .candy: return "糖果"
        case .cover: return "封面取色"
        case .mono: return "极简白"
        case .custom: return "自定义"
        }
    }

    func color(at t: Float) -> RGBColor {
        let t = min(max(t, 0), 1)
        switch self {
        case .rainbow:
            return RGBColor(hue: t * 0.84, saturation: 0.88, brightness: 1)
        case .sunset:
            return RGBColor(interpolating: [
                (0.0, RGBColor(red: 1.00, green: 0.26, blue: 0.22)),
                (0.45, RGBColor(red: 1.00, green: 0.63, blue: 0.16)),
                (1.0, RGBColor(red: 1.00, green: 0.24, blue: 0.67))
            ], at: t)
        case .ocean:
            return RGBColor(interpolating: [
                (0.0, RGBColor(red: 0.10, green: 0.85, blue: 0.92)),
                (0.48, RGBColor(red: 0.12, green: 0.43, blue: 1.00)),
                (1.0, RGBColor(red: 0.63, green: 0.34, blue: 1.00))
            ], at: t)
        case .neon:
            return RGBColor(interpolating: [
                (0.0, RGBColor(red: 0.16, green: 1.00, blue: 0.54)),
                (0.45, RGBColor(red: 0.13, green: 0.95, blue: 1.00)),
                (0.72, RGBColor(red: 0.93, green: 0.22, blue: 1.00)),
                (1.0, RGBColor(red: 1.00, green: 0.21, blue: 0.52))
            ], at: t)
        case .ice:
            return RGBColor(interpolating: [
                (0.0, RGBColor(red: 0.75, green: 0.96, blue: 1.00)),
                (0.55, RGBColor(red: 0.35, green: 0.72, blue: 1.00)),
                (1.0, RGBColor(red: 0.68, green: 0.54, blue: 1.00))
            ], at: t)
        case .aurora:
            return RGBColor(interpolating: [
                (0.0, RGBColor(red: 0.18, green: 1.00, blue: 0.56)),
                (0.34, RGBColor(red: 0.10, green: 0.90, blue: 0.95)),
                (0.68, RGBColor(red: 0.35, green: 0.46, blue: 1.00)),
                (1.0, RGBColor(red: 0.96, green: 0.30, blue: 0.86))
            ], at: t)
        case .cyber:
            return RGBColor(interpolating: [
                (0.0, RGBColor(red: 0.12, green: 0.95, blue: 1.00)),
                (0.38, RGBColor(red: 0.30, green: 0.32, blue: 1.00)),
                (0.68, RGBColor(red: 1.00, green: 0.16, blue: 0.88)),
                (1.0, RGBColor(red: 1.00, green: 0.88, blue: 0.18))
            ], at: t)
        case .sakura:
            return RGBColor(interpolating: [
                (0.0, RGBColor(red: 1.00, green: 0.83, blue: 0.90)),
                (0.42, RGBColor(red: 1.00, green: 0.45, blue: 0.69)),
                (0.74, RGBColor(red: 0.83, green: 0.43, blue: 0.95)),
                (1.0, RGBColor(red: 0.57, green: 0.49, blue: 1.00))
            ], at: t)
        case .ember:
            return RGBColor(interpolating: [
                (0.0, RGBColor(red: 0.76, green: 0.08, blue: 0.12)),
                (0.38, RGBColor(red: 1.00, green: 0.20, blue: 0.08)),
                (0.72, RGBColor(red: 1.00, green: 0.52, blue: 0.08)),
                (1.0, RGBColor(red: 1.00, green: 0.91, blue: 0.36))
            ], at: t)
        case .galaxy:
            return RGBColor(interpolating: [
                (0.0, RGBColor(red: 0.18, green: 0.38, blue: 0.95)),
                (0.36, RGBColor(red: 0.53, green: 0.24, blue: 0.96)),
                (0.68, RGBColor(red: 0.96, green: 0.28, blue: 0.74)),
                (1.0, RGBColor(red: 0.26, green: 0.94, blue: 0.94))
            ], at: t)
        case .candy:
            return RGBColor(interpolating: [
                (0.0, RGBColor(red: 0.32, green: 0.94, blue: 0.73)),
                (0.33, RGBColor(red: 0.32, green: 0.76, blue: 1.00)),
                (0.67, RGBColor(red: 0.72, green: 0.53, blue: 1.00)),
                (1.0, RGBColor(red: 1.00, green: 0.61, blue: 0.67))
            ], at: t)
        case .cover:
            return RGBColor(interpolating: [
                (0.0, RGBColor(red: 0.31, green: 0.87, blue: 0.90)),
                (1.0, RGBColor(red: 1.00, green: 0.35, blue: 0.56))
            ], at: t)
        case .mono:
            return RGBColor(red: 0.93, green: 0.96, blue: 1.00)
        case .custom:
            return RGBColor(red: 0.8, green: 0.8, blue: 1)
        }
    }
}

struct RGBColor: Equatable {
    var red: Float
    var green: Float
    var blue: Float

    init(red: Float, green: Float, blue: Float) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
    }

    init(hue: Float, saturation: Float, brightness: Float) {
        let h = (hue - floor(hue)) * 6
        let sector = Int(floor(h)) % 6
        let f = h - floor(h)
        let p = brightness * (1 - saturation)
        let q = brightness * (1 - f * saturation)
        let t = brightness * (1 - (1 - f) * saturation)
        switch sector {
        case 0: self.init(red: brightness, green: t, blue: p)
        case 1: self.init(red: q, green: brightness, blue: p)
        case 2: self.init(red: p, green: brightness, blue: t)
        case 3: self.init(red: p, green: q, blue: brightness)
        case 4: self.init(red: t, green: p, blue: brightness)
        default: self.init(red: brightness, green: p, blue: q)
        }
    }

    init(interpolating stops: [(Float, RGBColor)], at value: Float) {
        guard let first = stops.first else {
            self.init(red: 1, green: 1, blue: 1)
            return
        }
        if value <= first.0 {
            self = first.1
            return
        }
        for index in 1..<stops.count {
            let lower = stops[index - 1]
            let upper = stops[index]
            if value <= upper.0 {
                let amount = (value - lower.0) / max(upper.0 - lower.0, 0.0001)
                self.init(
                    red: lower.1.red + (upper.1.red - lower.1.red) * amount,
                    green: lower.1.green + (upper.1.green - lower.1.green) * amount,
                    blue: lower.1.blue + (upper.1.blue - lower.1.blue) * amount
                )
                return
            }
        }
        self = stops.last!.1
    }

    var color: Color {
        Color(red: Double(red), green: Double(green), blue: Double(blue))
    }

    var nsColor: NSColor {
        NSColor(calibratedRed: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: 1)
    }
}

enum CapturePhase: Equatable {
    case idle
    case requestingPermission
    case listening
    case permissionNeeded
    case failed(String)

    var title: String {
        switch self {
        case .idle: return "未监听"
        case .requestingPermission: return "正在连接系统音频…"
        case .listening: return "正在监听系统声音"
        case .permissionNeeded: return "需要屏幕录制权限"
        case .failed(let message): return message
        }
    }
}

struct SpectrumFrame: Equatable {
    var levels: [Float]
    var rms: Float
    var bass: Float
    var mid: Float
    var treble: Float
    var isActive: Bool

    static let silent = SpectrumFrame(
        levels: [Float](repeating: 0, count: SpectrumAnalyzer.bandCount),
        rms: 0,
        bass: 0,
        mid: 0,
        treble: 0,
        isActive: false
    )
}
