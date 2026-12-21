import AppKit
import MediaRemoteShim

@MainActor
final class FullscreenVisualizationController {
    static let shared = FullscreenVisualizationController()

    private var window: NSWindow?
    private var keyMonitor: Any?
    private var hintTimer: Timer?
    private let nowPlayingService = NowPlayingService()
    private weak var cardView: NowPlayingCardView?

    private init() {}

    func present(model: AppModel) {
        guard window == nil else {
            window?.makeKeyAndOrderFront(nil)
            return
        }

        // Ask while the normal settings window is visible. Asking after the
        // screen-saver-level fullscreen window is created hides the TCC prompt.
        if NSWorkspace.shared.runningApplications.contains(where: {
            $0.bundleIdentifier == "com.apple.Music"
        }) {
            _ = SWRequestAutomationPermissionForBundleIdentifier("com.apple.Music")
        }

        let screen = preferredScreen()
        let fullscreenWindow = FullscreenVisualizationWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        fullscreenWindow.backgroundColor = .black
        fullscreenWindow.isOpaque = true
        fullscreenWindow.hasShadow = false
        fullscreenWindow.isReleasedWhenClosed = false
        fullscreenWindow.level = .screenSaver
        fullscreenWindow.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .ignoresCycle
        ]
        fullscreenWindow.setFrame(screen.frame, display: true)

        let root = NSView(frame: screen.frame)
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.black.cgColor
        let renderer = SpectrumRenderer(
            model: model,
            audioState: model.audioState,
            fullscreenMode: true,
            primaryClickAction: { [weak self] in self?.close() }
        )
        renderer.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(renderer)
        NSLayoutConstraint.activate([
            renderer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            renderer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            renderer.topAnchor.constraint(equalTo: root.topAnchor),
            renderer.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])

        let hint = makeHintLabel()
        root.addSubview(hint)
        NSLayoutConstraint.activate([
            hint.topAnchor.constraint(equalTo: root.topAnchor, constant: 24),
            hint.centerXAnchor.constraint(equalTo: root.centerXAnchor)
        ])

        let card = NowPlayingCardView()
        root.addSubview(card)
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: root.topAnchor, constant: 24),
            card.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -26),
            card.widthAnchor.constraint(equalToConstant: NowPlayingCardView.fixedSize.width),
            card.heightAnchor.constraint(equalToConstant: NowPlayingCardView.fixedSize.height)
        ])
        cardView = card
        card.onPrevious = { [weak nowPlayingService] in
            nowPlayingService?.perform(.previous)
        }
        card.onPlayPause = { [weak nowPlayingService] in
            nowPlayingService?.perform(.togglePlayPause)
        }
        card.onNext = { [weak nowPlayingService] in
            nowPlayingService?.perform(.next)
        }
        card.onSeek = { [weak nowPlayingService] seconds in
            nowPlayingService?.seek(to: seconds)
        }
        nowPlayingService.onSnapshot = { [weak card] snapshot in
            card?.update(snapshot: snapshot)
        }
        nowPlayingService.onLyrics = { [weak card] identity, lines in
            card?.updateLyrics(identity: identity, lines: lines)
        }
        nowPlayingService.onMusicAccessDenied = { [weak card] denied in
            if denied {
                card?.showAppleMusicPermissionNeeded()
            }
        }

        fullscreenWindow.contentView = root
        window = fullscreenWindow
        NSApp.activate(ignoringOtherApps: true)
        fullscreenWindow.alphaValue = 0
        fullscreenWindow.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            fullscreenWindow.animator().alphaValue = 1
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) {
            [weak self] event in
            if event.keyCode == 53 {
                self?.close()
                return nil
            }
            return event
        }

        hintTimer?.invalidate()
        let timer = Timer(timeInterval: 3.0, repeats: false) { [weak hint] _ in
            MainActor.assumeIsolated {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.5
                    hint?.animator().alphaValue = 0
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        hintTimer = timer
        nowPlayingService.start()
    }

    func close() {
        guard let window else { return }
        hintTimer?.invalidate()
        hintTimer = nil
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        nowPlayingService.stop()
        cardView = nil
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            window.animator().alphaValue = 0
        } completionHandler: { [weak self, weak window] in
            Task { @MainActor in
                window?.orderOut(nil)
                window?.contentView = nil
                if self?.window === window {
                    self?.window = nil
                }
            }
        }
    }

    func exportSnapshot(to path: String) {
        guard let view = window?.contentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            return
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return }
        let url = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: url)
    }

    private func preferredScreen() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSApp.keyWindow?.screen
            ?? NSScreen.main
            ?? NSScreen.screens[0]
    }

    private func makeHintLabel() -> NSTextField {
        let label = NSTextField(labelWithString: "点击画面或按 ESC 退出全屏")
        label.translatesAutoresizingMaskIntoConstraints = false
        label.textColor = NSColor.white.withAlphaComponent(0.72)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.alignment = .center
        label.drawsBackground = false
        label.isBezeled = false
        label.wantsLayer = true
        label.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.35).cgColor
        label.layer?.cornerRadius = 12
        label.layer?.masksToBounds = true
        label.widthAnchor.constraint(equalToConstant: 230).isActive = true
        label.heightAnchor.constraint(equalToConstant: 28).isActive = true
        return label
    }
}

private final class FullscreenVisualizationWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
