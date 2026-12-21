@preconcurrency import ScreenCaptureKit
import CoreMedia
import Foundation

protocol SystemAudioCapturing: AnyObject {
    func start()
    func stop()
}

enum SystemAudioCaptureError: LocalizedError {
    case noDisplay
    case unsupportedAudioFormat

    var errorDescription: String? {
        switch self {
        case .noDisplay:
            return "没有找到可用的显示器"
        case .unsupportedAudioFormat:
            return "系统返回了不支持的音频格式"
        }
    }
}

final class SystemAudioCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    private let state: AudioVisualState
    private let onPhaseChange: (CapturePhase) -> Void
    private let analyzer = SpectrumAnalyzer(sampleRate: 48_000)
    private var stream: SCStream?
    private var generation = 0

    init(
        state: AudioVisualState,
        onPhaseChange: @escaping (CapturePhase) -> Void
    ) {
        self.state = state
        self.onPhaseChange = onPhaseChange
        super.init()
    }

    func start() {
        let currentGeneration = generation + 1
        generation = currentGeneration
        onPhaseChange(.requestingPermission)

        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(
                    false,
                    onScreenWindowsOnly: true
                )
                guard currentGeneration == generation else { return }
                guard let display = content.displays.first else {
                    throw SystemAudioCaptureError.noDisplay
                }

                let filter = SCContentFilter(
                    display: display,
                    excludingApplications: [],
                    exceptingWindows: []
                )
                let configuration = SCStreamConfiguration()
                configuration.width = 2
                configuration.height = 2
                configuration.minimumFrameInterval = CMTime(value: 1, timescale: 1)
                configuration.queueDepth = 3
                configuration.showsCursor = false
                if #available(macOS 15.0, *) {
                    // Output-only capture: never open or initialize a microphone stream.
                    configuration.captureMicrophone = false
                    configuration.microphoneCaptureDeviceID = nil
                }
                configuration.capturesAudio = true
                configuration.excludesCurrentProcessAudio = true
                configuration.sampleRate = 48_000
                configuration.channelCount = 2

                let newStream = SCStream(
                    filter: filter,
                    configuration: configuration,
                    delegate: self
                )
                let audioQueue = DispatchQueue(label: "app.soundwave.audio", qos: .userInteractive)
                try newStream.addStreamOutput(
                    self,
                    type: .audio,
                    sampleHandlerQueue: audioQueue
                )
                stream = newStream
                try await newStream.startCapture()
                guard currentGeneration == generation else {
                    try? await newStream.stopCapture()
                    return
                }
                onPhaseChange(.listening)
            } catch {
                guard currentGeneration == generation else { return }
                let nsError = error as NSError
                if nsError.domain == SCStreamErrorDomain,
                   nsError.code == SCStreamError.userDeclined.rawValue {
                    onPhaseChange(.permissionNeeded)
                } else {
                    let text = error.localizedDescription
                    if text.localizedCaseInsensitiveContains("permission")
                        || text.localizedCaseInsensitiveContains("declined")
                        || text.localizedCaseInsensitiveContains("not authorized") {
                        onPhaseChange(.permissionNeeded)
                    } else {
                        onPhaseChange(.failed(text))
                    }
                }
            }
        }
    }

    func stop() {
        generation += 1
        let oldStream = stream
        stream = nil
        if let oldStream {
            Task {
                try? await oldStream.stopCapture()
            }
        }
        state.reset()
        onPhaseChange(.idle)
    }

    func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of outputType: SCStreamOutputType
    ) {
        guard outputType == .audio else { return }
        guard let samples = extractMonoSamples(from: sampleBuffer) else { return }
        if let frame = analyzer.append(samples: samples) {
            state.update(frame)
        }
    }

    private func extractMonoSamples(from sampleBuffer: CMSampleBuffer) -> [Float]? {
        var requiredSize = 0
        var status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: &requiredSize,
            bufferListOut: nil,
            bufferListSize: 0,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            blockBufferOut: nil
        )
        guard requiredSize > 0 else { return nil }

        let rawPointer = UnsafeMutableRawPointer.allocate(
            byteCount: requiredSize,
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { rawPointer.deallocate() }
        let bufferList = rawPointer.bindMemory(to: AudioBufferList.self, capacity: 1)
        var blockBuffer: CMBlockBuffer?
        status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: bufferList,
            bufferListSize: requiredSize,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else { return nil }

        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        guard !buffers.isEmpty else { return nil }

        if buffers.count == 1 {
            let buffer = buffers[0]
            guard let data = buffer.mData, buffer.mDataByteSize > 0 else { return nil }
            let channelCount = max(Int(buffer.mNumberChannels), 1)
            let interleaved = data.assumingMemoryBound(to: Float.self)
            let frameCount = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / channelCount
            guard frameCount > 0 else { return nil }
            var mono = [Float](repeating: 0, count: frameCount)
            if channelCount == 1 {
                mono.withUnsafeMutableBufferPointer { destination in
                    destination.baseAddress?.update(from: interleaved, count: frameCount)
                }
            } else {
                for frame in 0..<frameCount {
                    var sum: Float = 0
                    for channel in 0..<channelCount {
                        sum += interleaved[frame * channelCount + channel]
                    }
                    mono[frame] = sum / Float(channelCount)
                }
            }
            return mono
        }

        let maxFrames = buffers.map {
            Int($0.mDataByteSize) / MemoryLayout<Float>.size / max(Int($0.mNumberChannels), 1)
        }.max() ?? 0
        guard maxFrames > 0 else { return nil }
        var mono = [Float](repeating: 0, count: maxFrames)
        for buffer in buffers {
            guard let data = buffer.mData else { continue }
            let input = data.assumingMemoryBound(to: Float.self)
            let count = min(
                maxFrames,
                Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / max(Int(buffer.mNumberChannels), 1)
            )
            for frame in 0..<count {
                mono[frame] += input[frame]
            }
        }
        let divisor = max(Float(buffers.count), 1)
        for index in mono.indices {
            mono[index] /= divisor
        }
        return mono
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        guard self.stream === stream else { return }
        self.stream = nil
        state.reset()
        onPhaseChange(.failed(error.localizedDescription))
    }
}

extension SystemAudioCapture: SystemAudioCapturing {}
