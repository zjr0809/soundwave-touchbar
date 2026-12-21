import AppKit
import Darwin

@MainActor
final class TouchBarController: NSObject, NSTouchBarDelegate {
    private let model: AppModel
    private let defaults = UserDefaults.standard
    private var isPresentedGlobally = false
    private var previousPresentationMode: String?
    private let presentationModeKey = "touchbar.previousPresentationMode"
    private let brightnessController = TouchBarBrightnessController()
    let touchBar = NSTouchBar()

    init(model: AppModel) {
        self.model = model
        super.init()
        touchBar.delegate = self
        touchBar.defaultItemIdentifiers = [.visualizer]
        touchBar.principalItemIdentifier = .visualizer
        touchBar.customizationAllowedItemIdentifiers = touchBar.defaultItemIdentifiers
    }

    /// Uses the private system-modal Touch Bar path used by Pock and MTMR.
    /// It remains visible after another application becomes frontmost.
    func presentGlobally() {
        guard !isPresentedGlobally else { return }
        isPresentedGlobally = true

        setSystemModalCloseBoxVisible(false)
        brightnessController.activateMaximum()
        presentSystemModal()

        let current = currentPresentationMode()
        if current != "app" {
            previousPresentationMode = current
            defaults.set(current, forKey: presentationModeKey)
        } else {
            previousPresentationMode = defaults.string(forKey: presentationModeKey)
                ?? "appWithControlStrip"
        }
        applyPresentationMode("app")
        restartControlStrip()
    }

    func dismissGlobally() {
        guard isPresentedGlobally else { return }
        isPresentedGlobally = false
        dismissSystemModal()
        brightnessController.restore()

        let restoreMode = previousPresentationMode
            ?? defaults.string(forKey: presentationModeKey)
            ?? "appWithControlStrip"
        applyPresentationMode(restoreMode)
        defaults.removeObject(forKey: presentationModeKey)
        previousPresentationMode = nil
        restartControlStrip()
        setSystemModalCloseBoxVisible(true)
    }

    func touchBar(
        _ touchBar: NSTouchBar,
        makeItemForIdentifier identifier: NSTouchBarItem.Identifier
    ) -> NSTouchBarItem? {
        switch identifier {
        case .visualizer:
            let item = NSCustomTouchBarItem(identifier: identifier)
            let view = SpectrumRenderer(
                model: model,
                audioState: model.audioState,
                touchBarInteractive: true
            )
            view.translatesAutoresizingMaskIntoConstraints = false
            let preferredWidth = view.widthAnchor.constraint(equalToConstant: 1_004)
            preferredWidth.priority = .defaultLow
            NSLayoutConstraint.activate([
                view.widthAnchor.constraint(greaterThanOrEqualToConstant: 320),
                preferredWidth,
                view.heightAnchor.constraint(equalToConstant: 30)
            ])
            view.setContentHuggingPriority(.defaultLow, for: .horizontal)
            view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            item.view = view
            item.visibilityPriority = .high
            return item

        default:
            return nil
        }
    }

    private func presentSystemModal() {
        let selector = NSSelectorFromString(
            "presentSystemModalTouchBar:placement:systemTrayItemIdentifier:"
        )
        guard let method = class_getClassMethod(NSTouchBar.self, selector),
              let metaclass = object_getClass(NSTouchBar.self) else { return }
        typealias Function = @convention(c) (
            AnyObject,
            Selector,
            NSTouchBar,
            Int64,
            NSString?
        ) -> Void
        let implementation = unsafeBitCast(
            method_getImplementation(method),
            to: Function.self
        )
        // placement 1 selects the full-width layout without Control Strip chrome.
        implementation(metaclass, selector, touchBar, 1, nil)
    }

    private func dismissSystemModal() {
        let selector = NSSelectorFromString("dismissSystemModalTouchBar:")
        guard let method = class_getClassMethod(NSTouchBar.self, selector),
              let metaclass = object_getClass(NSTouchBar.self) else { return }
        typealias Function = @convention(c) (AnyObject, Selector, NSTouchBar) -> Void
        let implementation = unsafeBitCast(
            method_getImplementation(method),
            to: Function.self
        )
        implementation(metaclass, selector, touchBar)
    }

    private func setSystemModalCloseBoxVisible(_ visible: Bool) {
        guard let handle = dlopen(
            "/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation",
            RTLD_NOW | RTLD_LOCAL
        ), let symbol = dlsym(
            handle,
            "DFRSystemModalShowsCloseBoxWhenFrontMost"
        ) else { return }
        typealias Function = @convention(c) (Bool) -> Void
        let implementation = unsafeBitCast(symbol, to: Function.self)
        implementation(visible)
    }

    private func currentPresentationMode() -> String {
        let domain = "com.apple.touchbar.agent" as CFString
        let key = "PresentationModeGlobal" as CFString
        return CFPreferencesCopyAppValue(key, domain) as? String ?? "appWithControlStrip"
    }

    private func applyPresentationMode(_ mode: String) {
        let domain = "com.apple.touchbar.agent" as CFString
        let key = "PresentationModeGlobal" as CFString
        CFPreferencesSetAppValue(key, mode as CFString, domain)
        CFPreferencesAppSynchronize(domain)
    }

    private func restartControlStrip() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        process.arguments = ["-x", "ControlStrip"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }
}

private extension NSTouchBarItem.Identifier {
    static let visualizer = NSTouchBarItem.Identifier("app.soundwave.touchbar.visualizer")
}
