import AppKit
import SwiftUI

struct ContentView: View {
    @ObservedObject var model: AppModel
    @State private var permissionHelpVisible = false

    var body: some View {
        ZStack {
            background

            ScrollView {
                VStack(spacing: 18) {
                    header
                    previewCard
                    HStack(alignment: .top, spacing: 16) {
                        VStack(spacing: 16) {
                            styleCard
                            paletteCard
                        }
                        .frame(maxWidth: .infinity)

                        VStack(spacing: 16) {
                            audioCard
                            feelCard
                        }
                        .frame(width: 320)
                    }
                }
                .padding(26)
                .frame(maxWidth: 1080)
                .frame(maxWidth: .infinity)
            }
        }
        .preferredColorScheme(.dark)
        .task {
            try? await Task.sleep(for: .milliseconds(650))
            if !model.demoMode, model.capturePhase == .idle {
                model.startCapture()
            }
        }
    }

    private var background: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.025, green: 0.03, blue: 0.05),
                    Color(red: 0.05, green: 0.035, blue: 0.075)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color.cyan.opacity(0.14), Color.cyan.opacity(0)],
                        center: .center,
                        startRadius: 0,
                        endRadius: 260
                    )
                )
                .frame(width: 520, height: 520)
                .offset(x: -390, y: -310)
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color.purple.opacity(0.15), Color.purple.opacity(0)],
                        center: .center,
                        startRadius: 0,
                        endRadius: 230
                    )
                )
                .frame(width: 460, height: 460)
                .offset(x: 420, y: 360)
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.cyan, .blue, .purple, .pink],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                Image(systemName: "waveform")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            }
            .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 3) {
                Text("声浪 · Touch Bar")
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                Text("把 Mac 正在播放的声音变成触控栏上的实时频谱")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            phaseBadge
        }
    }

    private var phaseBadge: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(phaseColor)
                .frame(width: 8, height: 8)
                .shadow(color: phaseColor.opacity(0.8), radius: 5)
            Text(statusLabel)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.white.opacity(0.07), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.08), lineWidth: 1))
    }

    private var statusLabel: String {
        if model.demoMode { return "演示模式" }
        return model.capturePhase.title
    }

    private var phaseColor: Color {
        if model.demoMode { return .purple }
        switch model.capturePhase {
        case .listening: return Color(red: 0.2, green: 0.95, blue: 0.62)
        case .requestingPermission: return .yellow
        case .permissionNeeded: return .orange
        case .failed: return .red
        case .idle: return .gray
        }
    }

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("实时预览", systemImage: "eye.fill")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Label("点击画面进入全屏", systemImage: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.cyan.opacity(0.86))
                    .padding(.trailing, 8)
                Text(model.style.title + " · " + model.palette.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.black)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [.white.opacity(0.22), .white.opacity(0.04)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1
                            )
                    )
                    .shadow(color: .black.opacity(0.6), radius: 20, y: 9)

                SpectrumPreview(model: model) {
                    FullscreenVisualizationController.shared.present(model: model)
                }
                    .overlay {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture {
                                FullscreenVisualizationController.shared.present(model: model)
                            }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(6)
            }
            .frame(height: 104)

            HStack(spacing: 12) {
                Image(systemName: "info.circle")
                    .foregroundStyle(.cyan.opacity(0.9))
                Text("已启用全局接管：即使打开哔哩哔哩或让视频全屏，整条 Touch Bar 仍会显示频谱。点左上角红叉只会隐藏设置窗口，监听继续在后台运行；可从菜单栏图标重新打开。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .cardStyle()
    }

    private var styleCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardTitle("可视化样式", subtitle: "16 种实时频谱形态", symbol: "sparkles.rectangle.stack")

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 112), spacing: 9)],
                spacing: 9
            ) {
                ForEach(VisualStyle.allCases) { style in
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            model.style = style
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: style.symbol)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(model.style == style ? styleAccent(style) : .secondary)
                                Spacer()
                                if model.style == style {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(styleAccent(style))
                                }
                            }
                            Text(style.title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.primary)
                            MiniStyleGlyph(style: style)
                                .frame(height: 18)
                        }
                        .padding(11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(
                                    model.style == style
                                        ? styleAccent(style).opacity(0.12)
                                        : Color.white.opacity(0.035)
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(
                                    model.style == style
                                        ? styleAccent(style).opacity(0.72)
                                        : Color.white.opacity(0.07),
                                    lineWidth: model.style == style ? 1.3 : 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Text(model.style.shortDescription)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)
        }
        .padding(18)
        .cardStyle()
    }

    private func styleAccent(_ style: VisualStyle) -> Color {
        switch style {
        case .wave: return .cyan
        case .bars: return Color(red: 0.36, green: 0.94, blue: 0.55)
        case .mirror: return Color(red: 0.48, green: 0.68, blue: 1.0)
        case .ridges: return Color(red: 1.0, green: 0.58, blue: 0.29)
        case .pulse: return .pink
        case .matrix: return Color(red: 0.35, green: 0.95, blue: 0.8)
        case .ripple: return Color(red: 0.26, green: 0.65, blue: 1.0)
        case .meteors: return Color(red: 1.0, green: 0.76, blue: 0.25)
        case .prism: return Color(red: 0.72, green: 0.42, blue: 1.0)
        case .flame: return Color(red: 1.0, green: 0.35, blue: 0.18)
        case .fireworks: return Color(red: 1.0, green: 0.38, blue: 0.66)
        case .echoes: return Color(red: 0.18, green: 0.86, blue: 1.0)
        case .auroraCurtain: return Color(red: 0.25, green: 0.96, blue: 0.68)
        case .vortex: return Color(red: 0.66, green: 0.43, blue: 1.0)
        case .helix: return Color(red: 0.26, green: 0.76, blue: 1.0)
        case .wallpaper: return Color(red: 0.90, green: 0.37, blue: 0.49)
        }
    }

    private var paletteCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardTitle("颜色", subtitle: "14 套渐变，包含封面取色", symbol: "paintpalette.fill")

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 66), spacing: 8)],
                spacing: 12
            ) {
                ForEach(ColorPalette.allCases) { palette in
                    Button {
                        model.palette = palette
                    } label: {
                        VStack(spacing: 7) {
                            ZStack {
                                Circle()
                                    .fill(paletteSwatch(palette))
                                if model.palette == palette {
                                    Circle()
                                        .stroke(Color.white, lineWidth: 2)
                                        .padding(-3)
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .black))
                                        .foregroundStyle(.white)
                                        .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                                }
                            }
                            .frame(width: 26, height: 26)
                            Text(palette.title)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(model.palette == palette ? .primary : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .help(palette.title)
                }
            }

            if model.palette == .custom {
                HStack(spacing: 14) {
                    ColorPicker("起始色", selection: $model.customStart, supportsOpacity: false)
                    ColorPicker("结束色", selection: $model.customEnd, supportsOpacity: false)
                    Spacer()
                    LinearGradient(
                        colors: [model.customStart, model.customEnd],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: 92, height: 10)
                    .clipShape(Capsule())
                }
                .font(.system(size: 12, weight: .medium))
                .padding(11)
                .background(.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if model.palette == .rainbow {
                HStack(spacing: 8) {
                    Image(systemName: "rainbow")
                        .foregroundStyle(.pink)
                    Text("低频橙红 → 中频青蓝 → 高频紫粉，颜色随频段和位置流动。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }

            Divider().overlay(.white.opacity(0.08))

            HStack(spacing: 10) {
                Image(systemName: "photo.stack.fill")
                    .foregroundStyle(.cyan)
                VStack(alignment: .leading, spacing: 1) {
                    Text("彩色背景")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("为所有可视化模式启用主题背景")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: $model.backgroundEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(.cyan)
            }

            if model.backgroundEnabled {
                Picker("背景来源", selection: $model.backgroundMode) {
                    ForEach(BackgroundMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
        .padding(18)
        .cardStyle()
        .animation(.easeInOut(duration: 0.2), value: model.palette)
        .animation(.easeInOut(duration: 0.2), value: model.backgroundEnabled)
    }

    private var audioCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardTitle("声音来源", subtitle: "只采集系统输出 · 永不使用麦克风", symbol: "speaker.wave.3.fill")

            Button {
                model.toggleListening()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: listenButtonSymbol)
                        .font(.system(size: 14, weight: .bold))
                    Text(listenButtonTitle)
                        .font(.system(size: 13, weight: .bold))
                    Spacer()
                    if model.capturePhase == .requestingPermission {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 40)
                .foregroundStyle(isListening ? .black : .white)
                .background(
                    LinearGradient(
                        colors: isListening
                            ? [Color(red: 0.35, green: 0.96, blue: 0.74), Color(red: 0.18, green: 0.83, blue: 0.95)]
                            : [Color.white.opacity(0.13), Color.white.opacity(0.08)],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(.white.opacity(isListening ? 0.15 : 0.12), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            Toggle(isOn: Binding(
                get: { model.demoMode },
                set: { model.setDemoMode($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("演示模式")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("无需权限，查看动态样式")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .tint(.purple)

            Divider().overlay(.white.opacity(0.08))

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: permissionIcon)
                        .foregroundStyle(permissionIconColor)
                    Text(model.capturePhase.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(2)
                }

                if model.capturePhase == .permissionNeeded {
                    Text("请在“隐私与安全性 → 系统音频录制”（旧系统为“屏幕与系统音频录制”）中允许“声浪”。它不会请求麦克风权限，授权后请重新打开应用。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("打开系统设置") {
                        model.openScreenRecordingSettings()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .tint(.orange)
                } else {
                    Text("仅从系统输出混音生成频谱，不打开麦克风、不添加麦克风采集流，也不会上传或保存声音。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(18)
        .cardStyle()
    }

    private var isListening: Bool {
        model.capturePhase == .listening || model.capturePhase == .requestingPermission
    }

    private var listenButtonTitle: String {
        switch model.capturePhase {
        case .listening: return "停止监听"
        case .requestingPermission: return "正在连接…"
        default: return "开始监听系统声音"
        }
    }

    private var listenButtonSymbol: String {
        isListening ? "stop.fill" : "waveform.badge.mic"
    }

    private var permissionIcon: String {
        if model.demoMode { return "sparkles" }
        switch model.capturePhase {
        case .listening: return "checkmark.circle.fill"
        case .permissionNeeded: return "hand.raised.fill"
        case .failed: return "exclamationmark.triangle.fill"
        default: return "shield.lefthalf.filled"
        }
    }

    private var permissionIconColor: Color {
        if model.demoMode { return .purple }
        switch model.capturePhase {
        case .listening: return .green
        case .permissionNeeded: return .orange
        case .failed: return .red
        default: return .cyan
        }
    }

    private var feelCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            cardTitle("显示手感", subtitle: "实时调整，无需重启", symbol: "slider.horizontal.3")

            sliderRow(
                title: "灵敏度",
                value: model.sensitivity,
                range: 0.55...3.0,
                display: String(format: "%.2f×", model.sensitivity)
            ) { model.sensitivity = $0 }

            sliderRow(
                title: "平滑",
                value: model.smoothing,
                range: 0...0.9,
                display: "\(Int(model.smoothing * 100))%"
            ) { model.smoothing = $0 }

            Divider().overlay(.white.opacity(0.08))

            Toggle("显示峰值线", isOn: $model.showPeaks)
                .font(.system(size: 12, weight: .medium))
                .toggleStyle(.switch)
                .tint(.cyan)
            Toggle("镜像倒影", isOn: $model.reflection)
                .font(.system(size: 12, weight: .medium))
                .toggleStyle(.switch)
                .tint(.cyan)
            Toggle("流动配色", isOn: $model.animateColors)
                .font(.system(size: 12, weight: .medium))
                .toggleStyle(.switch)
                .tint(.cyan)
            Toggle("低频节拍增强", isOn: $model.beatBoost)
                .font(.system(size: 12, weight: .medium))
                .toggleStyle(.switch)
                .tint(.cyan)
            Toggle("Touch Bar 居中歌词", isOn: $model.showTouchBarLyrics)
                .font(.system(size: 12, weight: .medium))
                .toggleStyle(.switch)
                .tint(.cyan)

            HStack(spacing: 8) {
                Image(systemName: "gearshape")
                    .foregroundStyle(.secondary)
                Text("Touch Bar 显示期间保持最高亮度并阻止自动熄灭；关闭设置窗口不会退出。轻点左、中、右区域可切换样式、配色和监听。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .cardStyle()
    }

    private func cardTitle(_ title: String, subtitle: String, symbol: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.cyan)
                .frame(width: 28, height: 28)
                .background(.cyan.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 14, weight: .bold))
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private func sliderRow(
        title: String,
        value: Double,
        range: ClosedRange<Double>,
        display: String,
        set: @escaping (Double) -> Void
    ) -> some View {
        VStack(spacing: 7) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(display)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Slider(
                value: Binding(get: { value }, set: set),
                in: range
            )
            .tint(.cyan)
        }
    }

    private func paletteSwatch(_ palette: ColorPalette) -> LinearGradient {
        if palette == .cover {
            return LinearGradient(
                colors: [
                    model.wallpaperPrimary.color,
                    model.wallpaperSecondary.color
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        if palette == .custom {
            return LinearGradient(
                colors: [model.customStart, model.customEnd],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            colors: [
                palette.color(at: 0).color,
                palette.color(at: 0.45).color,
                palette.color(at: 0.75).color,
                palette.color(at: 1).color
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

private struct SpectrumPreview: NSViewRepresentable {
    @ObservedObject var model: AppModel
    let onClick: () -> Void

    func makeNSView(context: Context) -> SpectrumRenderer {
        let view = SpectrumRenderer(
            model: model,
            audioState: model.audioState,
            primaryClickAction: onClick
        )
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }

    func updateNSView(_ nsView: SpectrumRenderer, context: Context) {}
}

private struct MiniStyleGlyph: View {
    let style: VisualStyle
    private let heights: [CGFloat] = [0.22, 0.42, 0.78, 0.56, 0.92, 0.67, 0.38, 0.7, 0.48, 0.28]

    var body: some View {
        GeometryReader { geometry in
            switch style {
            case .wave:
                Canvas { context, size in
                    var path = Path()
                    for (index, value) in heights.enumerated() {
                        let point = CGPoint(
                            x: CGFloat(index) / CGFloat(heights.count - 1) * size.width,
                            y: size.height * (1 - value)
                        )
                        if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    context.stroke(path, with: .color(.cyan), lineWidth: 2)
                }
            case .bars:
                bars(in: geometry.size, mirror: false)
            case .mirror:
                bars(in: geometry.size, mirror: true)
            case .ridges:
                HStack(alignment: .bottom, spacing: 3) {
                    Spacer()
                    Image(systemName: "mountain.2.fill")
                        .font(.system(size: 15))
                    Image(systemName: "mountain.2.fill")
                        .font(.system(size: 15))
                        .scaleEffect(x: -1, y: 1)
                    Spacer()
                }
                .foregroundStyle(.orange.opacity(0.9))
            case .pulse:
                HStack(spacing: 3) {
                    Spacer()
                    Circle().fill(.pink).frame(width: 6, height: 6)
                    Circle().stroke(.pink, lineWidth: 1.5).frame(width: 13, height: 13)
                    Circle().stroke(.pink.opacity(0.45), lineWidth: 1.2).frame(width: 18, height: 18)
                    Spacer()
                }
            case .matrix:
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 6),
                    spacing: 2
                ) {
                    ForEach(0..<12, id: \.self) { index in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(index % 4 < (index % 3) + 1 ? Color.teal : Color.white.opacity(0.12))
                            .frame(height: 5)
                    }
                }
            case .ripple:
                Canvas { context, size in
                    for layer in 0..<3 {
                        var path = Path()
                        for pointIndex in 0...24 {
                            let progress = CGFloat(pointIndex) / 24
                            let x = progress * size.width
                            let y = size.height * 0.5
                                + sin(progress * 19 + CGFloat(layer) * 1.3) * size.height * 0.24
                            if pointIndex == 0 { path.move(to: CGPoint(x: x, y: y)) }
                            else { path.addLine(to: CGPoint(x: x, y: y)) }
                        }
                        context.stroke(
                            path,
                            with: .color(layer == 0 ? .cyan : .blue.opacity(0.55)),
                            lineWidth: 1.6
                        )
                    }
                }
            case .meteors:
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(Array(heights.enumerated()), id: \.offset) { index, value in
                        VStack(spacing: 1) {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 3, height: 3)
                            ForEach(0..<3, id: \.self) { trail in
                                Circle()
                                    .fill((index % 2 == 0 ? Color.orange : Color.yellow).opacity(0.7 - Double(trail) * 0.2))
                                    .frame(width: 2.2, height: 2.2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .bottom)
                        .offset(y: -(value - 0.35) * 10)
                    }
                }
            case .prism:
                Canvas { context, size in
                    for layer in 0..<3 {
                        var path = Path()
                        for pointIndex in 0...20 {
                            let progress = CGFloat(pointIndex) / 20
                            let x = progress * size.width
                            let y = size.height * 0.5
                                + CGFloat(layer - 1) * 3
                                + sin(progress * 10 + CGFloat(layer) * 1.8) * size.height * 0.24
                            if pointIndex == 0 { path.move(to: CGPoint(x: x, y: y)) }
                            else { path.addLine(to: CGPoint(x: x, y: y)) }
                        }
                        context.stroke(
                            path,
                            with: .color([Color.purple, .pink, .orange][layer].opacity(0.9)),
                            lineWidth: 2.8
                        )
                    }
                }
            case .flame:
                Canvas { context, size in
                    for index in 0..<8 {
                        let progress = CGFloat(index) / 7
                        let flameHeight = (0.45 + 0.5 * abs(sin(progress * 3.4 + 0.7)))
                            * size.height
                        let rect = CGRect(
                            x: progress * (size.width - 5),
                            y: size.height - flameHeight,
                            width: 5,
                            height: flameHeight
                        )
                        context.fill(
                            Path(roundedRect: rect, cornerRadius: 3),
                            with: .color(index % 2 == 0 ? .orange : .red)
                        )
                    }
                }
            case .fireworks:
                ZStack {
                    Image(systemName: "burst.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.pink)
                    Circle()
                        .fill(.yellow)
                        .frame(width: 3.5, height: 3.5)
                }
            case .echoes:
                ZStack {
                    Ellipse()
                        .stroke(.cyan.opacity(0.45), lineWidth: 1.3)
                        .frame(width: 38, height: 15)
                    Ellipse()
                        .stroke(.cyan, lineWidth: 1.6)
                        .frame(width: 22, height: 9)
                    Circle()
                        .fill(.white)
                        .frame(width: 3.5, height: 3.5)
                }
            case .auroraCurtain:
                HStack(alignment: .top, spacing: 4) {
                    ForEach(0..<5, id: \.self) { index in
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.green.opacity(0.9),
                                        Color.cyan.opacity(0.55),
                                        Color.purple.opacity(0.08)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(maxWidth: .infinity)
                            .frame(height: CGFloat(11 + (index % 3) * 3))
                    }
                }
            case .vortex:
                Image(systemName: "hurricane")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.cyan, .purple, .pink],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            case .helix:
                Canvas { context, size in
                    for strand in 0..<2 {
                        var path = Path()
                        for pointIndex in 0...28 {
                            let progress = CGFloat(pointIndex) / 28
                            let x = progress * size.width
                            let y = size.height * 0.5
                                + sin(progress * .pi * 5 + CGFloat(strand) * .pi)
                                * size.height * 0.36
                            if pointIndex == 0 { path.move(to: CGPoint(x: x, y: y)) }
                            else { path.addLine(to: CGPoint(x: x, y: y)) }
                        }
                        context.stroke(
                            path,
                            with: .color(strand == 0 ? .cyan : .purple),
                            lineWidth: 1.8
                        )
                    }
                }
            case .wallpaper:
                ZStack {
                    LinearGradient(
                        colors: [
                            Color(red: 0.30, green: 0.58, blue: 0.60),
                            Color(red: 0.31, green: 0.18, blue: 0.23),
                            Color(red: 0.72, green: 0.29, blue: 0.34)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    HStack(alignment: .bottom, spacing: 3) {
                        ForEach(0..<8, id: \.self) { index in
                            Rectangle()
                                .fill(index < 3 ? Color.cyan : (index < 6 ? Color.purple : Color.pink))
                                .frame(maxWidth: .infinity)
                                .frame(height: CGFloat([4, 10, 16, 12, 18, 13, 8, 4][index]))
                        }
                    }
                    .padding(.horizontal, 3)
                }
                .clipShape(RoundedRectangle(cornerRadius: 3))
            }
        }
    }

    private func bars(in size: CGSize, mirror: Bool) -> some View {
        HStack(alignment: mirror ? .center : .bottom, spacing: 2) {
            ForEach(Array(heights.enumerated()), id: \.offset) { _, value in
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: mirror ? [.blue, .cyan] : [.green, .cyan],
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: max(3, value * size.height))
            }
        }
    }
}

private extension View {
    func cardStyle() -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(Color(red: 0.065, green: 0.07, blue: 0.105).opacity(0.90))
                    .overlay(
                        RoundedRectangle(cornerRadius: 17, style: .continuous)
                            .fill(Color.white.opacity(0.025))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [.white.opacity(0.12), .white.opacity(0.035)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: .black.opacity(0.22), radius: 16, y: 7)
    }
}
