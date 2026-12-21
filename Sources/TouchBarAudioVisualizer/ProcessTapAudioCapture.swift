import CoreAudio
import Foundation

@available(macOS 14.2, *)
final class ProcessTapAudioCapture {
    private let state: AudioVisualState
    private let onPhaseChange: (CapturePhase) -> Void
    private let analyzer = SpectrumAnalyzer(sampleRate: 48_000)
    private let queue = DispatchQueue(
        label: "app.soundwave.system-output-tap",
        qos: .userInteractive
    )
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private var isRunning = false

    init(
        state: AudioVisualState,
        onPhaseChange: @escaping (CapturePhase) -> Void
    ) {
        self.state = state
        self.onPhaseChange = onPhaseChange
    }

    func start() {
        guard !isRunning else { return }
        onPhaseChange(.requestingPermission)

        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.name = "声浪系统输出"
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = .unmuted

        var createdTapID = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(description, &createdTapID)
        guard tapStatus == noErr else {
            reportFailure(tapStatus)
            return
        }
        tapID = createdTapID

        let aggregateDescription: [String: Any] = [
            kAudioAggregateDeviceNameKey: "SoundWave System Output",
            kAudioAggregateDeviceUIDKey: "app.soundwave.output.\(UUID().uuidString)",
            kAudioAggregateDeviceSubDeviceListKey: [],
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapListKey: [
                [kAudioSubTapUIDKey: description.uuid.uuidString]
            ],
            kAudioAggregateDeviceTapAutoStartKey: false
        ]

        var createdAggregateID = AudioObjectID(kAudioObjectUnknown)
        let aggregateStatus = AudioHardwareCreateAggregateDevice(
            aggregateDescription as CFDictionary,
            &createdAggregateID
        )
        guard aggregateStatus == noErr else {
            cleanup()
            reportFailure(aggregateStatus)
            return
        }
        aggregateID = createdAggregateID

        var createdIOProcID: AudioDeviceIOProcID?
        let ioStatus = AudioDeviceCreateIOProcIDWithBlock(
            &createdIOProcID,
            aggregateID,
            queue
        ) { [weak self] _, inputData, _, _, _ in
            self?.handleAudio(inputData)
        }
        guard ioStatus == noErr, let createdIOProcID else {
            cleanup()
            reportFailure(ioStatus)
            return
        }
        ioProcID = createdIOProcID

        let startStatus = AudioDeviceStart(aggregateID, createdIOProcID)
        guard startStatus == noErr else {
            cleanup()
            reportFailure(startStatus)
            return
        }

        isRunning = true
        onPhaseChange(.listening)
    }

    func stop() {
        guard isRunning || tapID != kAudioObjectUnknown else { return }
        isRunning = false
        cleanup()
        state.reset()
        onPhaseChange(.idle)
    }

    private func handleAudio(_ inputData: UnsafePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(
            UnsafeMutablePointer(mutating: inputData)
        )
        guard !buffers.isEmpty else { return }

        let frameCount = buffers.map { Int($0.mDataByteSize) / MemoryLayout<Float>.size }.max() ?? 0
        guard frameCount > 0 else { return }
        var mono = [Float](repeating: 0, count: frameCount)
        var contributingBuffers = 0

        for buffer in buffers {
            guard let data = buffer.mData, buffer.mDataByteSize > 0 else { continue }
            let samples = data.assumingMemoryBound(to: Float.self)
            let sampleCount = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
            let channels = max(Int(buffer.mNumberChannels), 1)
            let frames = sampleCount / channels
            guard frames > 0 else { continue }

            if channels == 1 && buffers.count > 1 {
                for frame in 0..<min(frames, frameCount) {
                    mono[frame] += samples[frame]
                }
                contributingBuffers += 1
            } else {
                for frame in 0..<min(frames, frameCount) {
                    var sum: Float = 0
                    for channel in 0..<channels {
                        sum += samples[frame * channels + channel]
                    }
                    mono[frame] += sum / Float(channels)
                }
                contributingBuffers += 1
            }
        }

        guard contributingBuffers > 0 else { return }
        if buffers.count > 1 {
            let divisor = Float(contributingBuffers)
            for index in mono.indices {
                mono[index] /= divisor
            }
        }
        if let frame = analyzer.append(samples: mono) {
            state.update(frame)
        }
    }

    private func cleanup() {
        if aggregateID != kAudioObjectUnknown, let ioProcID {
            AudioDeviceStop(aggregateID, ioProcID)
            AudioDeviceDestroyIOProcID(aggregateID, ioProcID)
            self.ioProcID = nil
        }
        if aggregateID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = kAudioObjectUnknown
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = kAudioObjectUnknown
        }
    }

    private func reportFailure(_ status: OSStatus) {
        if status == kAudioHardwareIllegalOperationError
            || status == kAudioHardwareUnsupportedOperationError {
            onPhaseChange(.permissionNeeded)
        } else {
            onPhaseChange(.failed("纯系统输出采集失败（\(status)）"))
        }
    }
}

@available(macOS 14.2, *)
extension ProcessTapAudioCapture: SystemAudioCapturing {}
