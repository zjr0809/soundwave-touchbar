import AppKit
import Darwin
import ObjectiveC

/// Drives the Touch Bar/keyboard backlight controller used by macOS.
/// The framework and selectors are resolved at runtime so a system without
/// this private interface simply keeps its current brightness.
@MainActor
final class TouchBarBrightnessController {
    private typealias GetBrightness = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias SetBrightness = @convention(c) (
        AnyObject,
        Selector,
        Float,
        UInt64
    ) -> Bool
    private typealias SuspendDimming = @convention(c) (
        AnyObject,
        Selector,
        Bool,
        UInt64
    ) -> Bool
    private typealias CreateDFRClient = @convention(c) () -> UnsafeMutableRawPointer?
    private typealias DFRTurnOn = @convention(c) (UnsafeMutableRawPointer) -> Void
    private typealias DFRSetDimmingStep = @convention(c) (
        UnsafeMutableRawPointer,
        UInt32
    ) -> Void
    private typealias DFRGetDimmingStep = @convention(c) (
        UnsafeMutableRawPointer
    ) -> UInt32
    private typealias DFRCopyProperty = @convention(c) (
        AnyObject,
        Selector,
        NSString
    ) -> Unmanaged<NSDictionary>?
    private typealias DFRSetProperty = @convention(c) (
        AnyObject,
        Selector,
        NSNumber,
        NSString
    ) -> Void

    private let client: NSObject?
    private let deviceID: UInt64?
    private let getImplementation: GetBrightness?
    private let setImplementation: SetBrightness?
    private let suspendImplementation: SuspendDimming?
    private let getSelector = NSSelectorFromString("brightnessForKeyboard:")
    private let setSelector = NSSelectorFromString("setBrightness:forKeyboard:")
    private let dimmingSelector = NSSelectorFromString("suspendIdleDimming:forKeyboard:")
    private var originalBrightness: Float?
    private var timer: Timer?
    private var dfrClient: UnsafeMutableRawPointer?
    private var dfrTurnOn: DFRTurnOn?
    private var dfrSetDimmingStep: DFRSetDimmingStep?
    private var dfrGetDimmingStep: DFRGetDimmingStep?
    private var originalDFRDimmingStep: UInt32?
    private var dfrPropertyClient: NSObject?
    private var dfrCopyProperty: DFRCopyProperty?
    private var dfrSetProperty: DFRSetProperty?
    private let dfrCopyPropertySelector = NSSelectorFromString("copyPropertyForKey:")
    private let dfrSetPropertySelector = NSSelectorFromString("setProperty:forKey:")
    private var originalDFRBrightness: NSNumber?
    private var displayWakeActivity: NSObjectProtocol?
    private var originalDimMethod: Method?
    private var originalDimImplementation: IMP?
    private var replacementDimImplementation: IMP?

    init() {
        _ = dlopen(
            "/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness",
            RTLD_LAZY | RTLD_LOCAL
        )
        guard let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type,
              class_getInstanceMethod(cls, getSelector) != nil,
              class_getInstanceMethod(cls, setSelector) != nil else {
            client = nil
            deviceID = nil
            getImplementation = nil
            setImplementation = nil
            suspendImplementation = nil
            return
        }

        let instance = cls.init()
        let ids = instance.perform(
            NSSelectorFromString("copyKeyboardBacklightIDs")
        )?.takeRetainedValue() as? [NSNumber]
        client = instance
        deviceID = ids?.first?.uint64Value
        getImplementation = unsafeBitCast(
            class_getMethodImplementation(cls, getSelector),
            to: GetBrightness.self
        )
        setImplementation = unsafeBitCast(
            class_getMethodImplementation(cls, setSelector),
            to: SetBrightness.self
        )
        if class_getInstanceMethod(cls, dimmingSelector) != nil {
            suspendImplementation = unsafeBitCast(
                class_getMethodImplementation(cls, dimmingSelector),
                to: SuspendDimming.self
            )
        } else {
            suspendImplementation = nil
        }
        configureDFRDisplayControl()
    }

    func activateMaximum() {
        guard let client, let deviceID, let getImplementation else {
            return
        }
        if originalBrightness == nil {
            originalBrightness = getImplementation(client, getSelector, deviceID)
        }
        if originalDFRDimmingStep == nil, let dfrClient, let dfrGetDimmingStep {
            originalDFRDimmingStep = dfrGetDimmingStep(dfrClient)
        }
        if originalDFRBrightness == nil {
            originalDFRBrightness = readDFRDisplayBrightness()
        }
        if displayWakeActivity == nil {
            displayWakeActivity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleDisplaySleepDisabled],
                reason: "Keep the Touch Bar audio visualizer awake and visible"
            )
        }
        installFunctionRowDimmingOverride()
        applyMaximum()

        timer?.invalidate()
        // Refresh twice per second; the AppKit dimming override handles
        // instantaneous dimming requests between these low-energy checks.
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.applyMaximum()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func applyMaximum() {
        guard let client, let deviceID, let setImplementation else { return }
        _ = suspendImplementation?(client, dimmingSelector, true, deviceID)
        _ = setImplementation(client, setSelector, 1, deviceID)
        if let dfrClient {
            dfrTurnOn?(dfrClient)
            dfrSetDimmingStep?(dfrClient, 0)
        }
        if let dfrPropertyClient, let dfrSetProperty {
            dfrSetProperty(
                dfrPropertyClient,
                dfrSetPropertySelector,
                NSNumber(value: 1.0),
                "DisplayBrightness"
            )
        }
    }

    func restore() {
        timer?.invalidate()
        timer = nil
        if let displayWakeActivity {
            ProcessInfo.processInfo.endActivity(displayWakeActivity)
            self.displayWakeActivity = nil
        }
        restoreFunctionRowDimmingOverride()
        guard let client, let deviceID, let setImplementation else {
            originalBrightness = nil
            return
        }
        _ = suspendImplementation?(client, dimmingSelector, false, deviceID)
        if let originalBrightness {
            _ = setImplementation(
                client,
                setSelector,
                min(max(originalBrightness, 0), 1),
                deviceID
            )
        }
        if let dfrClient, let originalDFRDimmingStep {
            dfrSetDimmingStep?(dfrClient, originalDFRDimmingStep)
        }
        if let dfrPropertyClient,
           let dfrSetProperty,
           let originalDFRBrightness {
            dfrSetProperty(
                dfrPropertyClient,
                dfrSetPropertySelector,
                originalDFRBrightness,
                "DisplayBrightness"
            )
        }
        originalBrightness = nil
        originalDFRDimmingStep = nil
        originalDFRBrightness = nil
    }

    private func configureDFRDisplayControl() {
        guard let handle = dlopen(
            "/System/Library/PrivateFrameworks/DFRBrightness.framework/DFRBrightness",
            RTLD_NOW | RTLD_LOCAL
        ), let createSymbol = dlsym(handle, "DFRBrightnessClientCreate"),
        let turnOnSymbol = dlsym(handle, "DFRBrightnessClientDisplayTurnOn"),
        let setStepSymbol = dlsym(
            handle,
            "DFRBrightnessClientDisplaySetDimmingStep"
        ),
        let getStepSymbol = dlsym(handle, "DFRBrightnessClientGetDimmingStep") else {
            return
        }
        let create = unsafeBitCast(createSymbol, to: CreateDFRClient.self)
        guard let client = create() else { return }
        dfrClient = client
        dfrTurnOn = unsafeBitCast(turnOnSymbol, to: DFRTurnOn.self)
        dfrSetDimmingStep = unsafeBitCast(
            setStepSymbol,
            to: DFRSetDimmingStep.self
        )
        dfrGetDimmingStep = unsafeBitCast(
            getStepSymbol,
            to: DFRGetDimmingStep.self
        )

        guard let propertyClass = NSClassFromString("DFRBrightnessClient") as? NSObject.Type,
              class_getInstanceMethod(
                  propertyClass,
                  dfrCopyPropertySelector
              ) != nil,
              class_getInstanceMethod(
                  propertyClass,
                  dfrSetPropertySelector
              ) != nil else {
            return
        }
        dfrPropertyClient = propertyClass.init()
        dfrCopyProperty = unsafeBitCast(
            class_getMethodImplementation(
                propertyClass,
                dfrCopyPropertySelector
            ),
            to: DFRCopyProperty.self
        )
        dfrSetProperty = unsafeBitCast(
            class_getMethodImplementation(
                propertyClass,
                dfrSetPropertySelector
            ),
            to: DFRSetProperty.self
        )
    }

    private func readDFRDisplayBrightness() -> NSNumber? {
        guard let dfrPropertyClient,
              let dfrCopyProperty,
              let dictionary = dfrCopyProperty(
                  dfrPropertyClient,
                  dfrCopyPropertySelector,
                  "DisplayBrightness"
              )?.takeRetainedValue() else {
            return nil
        }
        return dictionary["Brightness"] as? NSNumber
    }

    private func installFunctionRowDimmingOverride() {
        guard originalDimMethod == nil,
              let functionRowClass = NSClassFromString("NSFunctionRow") else {
            return
        }
        let selector = NSSelectorFromString("markActiveFunctionRowsAsDimmed:")
        guard let method = class_getClassMethod(functionRowClass, selector) else {
            return
        }
        typealias DimmingFunction = @convention(c) (
            AnyObject,
            Selector,
            Bool
        ) -> Void
        typealias DimmingBlock = @convention(block) (
            AnyObject,
            Selector,
            Bool
        ) -> Void

        let original = method_getImplementation(method)
        let originalFunction = unsafeBitCast(original, to: DimmingFunction.self)
        let replacement: DimmingBlock = {
            target, command, _ in
            // AppKit still calls this after DFR brightness has been restored.
            // Always forward "not dimmed" while the visualizer owns the bar.
            originalFunction(target, command, false)
        }
        let replacementImplementation = imp_implementationWithBlock(replacement)
        originalDimMethod = method
        originalDimImplementation = original
        replacementDimImplementation = replacementImplementation
        method_setImplementation(method, replacementImplementation)
    }

    private func restoreFunctionRowDimmingOverride() {
        if let method = originalDimMethod,
           let original = originalDimImplementation {
            method_setImplementation(method, original)
        }
        originalDimMethod = nil
        originalDimImplementation = nil
        replacementDimImplementation = nil
    }
}
