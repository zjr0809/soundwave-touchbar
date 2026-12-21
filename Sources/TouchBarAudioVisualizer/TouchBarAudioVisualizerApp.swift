import AppKit
import SwiftUI

@main
struct TouchBarAudioVisualizerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("声浪 · Touch Bar") {
            ContentView(model: model)
                .frame(minWidth: 920, minHeight: 700)
                .background(WindowBridge { window in
                    appDelegate.configure(window: window, model: model)
                })
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("可视化") {
                Button("下一种样式") {
                    model.cycleStyle()
                }
                .keyboardShortcut("]", modifiers: [.command, .shift])

                Button("下一种配色") {
                    model.cyclePalette()
                }
                .keyboardShortcut("\\", modifiers: [.command, .shift])

                Divider()

                Button(model.demoMode ? "停止演示" : "演示模式") {
                    model.setDemoMode(!model.demoMode)
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var touchBarController: TouchBarController?
    private var configuredWindow: NSWindow?
    private var snapshotStarted = false
    private var fullscreenTestStarted = false
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        ProcessInfo.processInfo.disableAutomaticTermination(
            "Touch Bar visualizer continues while its settings window is closed"
        )
        setupStatusItem()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        showSettingsWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        FullscreenVisualizationController.shared.close()
        touchBarController?.dismissGlobally()
    }

    func configure(window: NSWindow, model: AppModel) {
        if touchBarController == nil {
            touchBarController = TouchBarController(model: model)
        }
        if configuredWindow !== window {
            configuredWindow = window
            window.title = "声浪 · Touch Bar"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.backgroundColor = .black
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.center()
            window.setContentSize(NSSize(width: 1040, height: 780))
            window.minSize = NSSize(width: 920, height: 700)
            touchBarController?.presentGlobally()

            DispatchQueue.main.async {
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            }

            if let snapshotPath = ProcessInfo.processInfo.environment["SOUNDWAVE_SNAPSHOT_PATH"],
               !snapshotStarted {
                snapshotStarted = true
                if let styleName = ProcessInfo.processInfo.environment["SOUNDWAVE_SNAPSHOT_STYLE"],
                   let style = VisualStyle(rawValue: styleName) {
                    model.style = style
                }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(900))
                    model.setDemoMode(true)
                    try? await Task.sleep(for: .milliseconds(900))
                    exportSnapshot(of: window, to: snapshotPath)
                }
            }

            if ProcessInfo.processInfo.environment["SOUNDWAVE_FULLSCREEN_TEST"] == "1",
               !fullscreenTestStarted {
                fullscreenTestStarted = true
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(700))
                    if ProcessInfo.processInfo.environment["SOUNDWAVE_FULLSCREEN_SNAPSHOT_PATH"] != nil {
                        model.setDemoMode(true)
                    }
                    FullscreenVisualizationController.shared.present(model: model)
                    if let path = ProcessInfo.processInfo.environment[
                        "SOUNDWAVE_FULLSCREEN_SNAPSHOT_PATH"
                    ] {
                        try? await Task.sleep(for: .milliseconds(1800))
                        FullscreenVisualizationController.shared.exportSnapshot(to: path)
                    }
                }
            }
        }
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(
            systemSymbolName: "waveform.circle.fill",
            accessibilityDescription: "声浪 TouchBar"
        )
        item.button?.toolTip = "声浪 TouchBar 正在后台运行"

        let menu = NSMenu()
        let open = NSMenuItem(
            title: "打开声浪设置",
            action: #selector(showSettingsWindow),
            keyEquivalent: ""
        )
        open.target = self
        menu.addItem(open)
        menu.addItem(.separator())

        let status = NSMenuItem(
            title: "可视化与声音监听正在后台运行",
            action: nil,
            keyEquivalent: ""
        )
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: "退出并恢复正常 Touch Bar",
            action: #selector(quitApplication),
            keyEquivalent: "q"
        )
        quit.target = self
        menu.addItem(quit)
        item.menu = menu
        statusItem = item
    }

    @objc private func showSettingsWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if configuredWindow?.isMiniaturized == true {
            configuredWindow?.deminiaturize(nil)
        }
        configuredWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func quitApplication() {
        NSApp.terminate(nil)
    }

    private func exportSnapshot(of window: NSWindow, to path: String) {
        guard let view = window.contentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return }
        let url = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: url)
    }
}

private struct WindowBridge: NSViewRepresentable {
    let configure: (NSWindow) -> Void

    func makeNSView(context: Context) -> WindowReadingView {
        WindowReadingView(configure: configure)
    }

    func updateNSView(_ nsView: WindowReadingView, context: Context) {
        nsView.configure = configure
        nsView.attach()
    }
}

final class WindowReadingView: NSView {
    var configure: (NSWindow) -> Void

    init(configure: @escaping (NSWindow) -> Void) {
        self.configure = configure
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        attach()
    }

    func attach() {
        guard let window else { return }
        DispatchQueue.main.async { [weak self] in
            self?.configure(window)
        }
    }
}
