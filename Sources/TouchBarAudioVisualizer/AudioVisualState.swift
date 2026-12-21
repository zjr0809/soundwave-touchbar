import Foundation

final class AudioVisualState {
    private let lock = NSLock()
    private var frame = SpectrumFrame.silent

    func update(_ newFrame: SpectrumFrame) {
        lock.lock()
        frame = newFrame
        lock.unlock()
    }

    func snapshot() -> SpectrumFrame {
        lock.lock()
        let copy = frame
        lock.unlock()
        return copy
    }

    func reset() {
        update(.silent)
    }
}
