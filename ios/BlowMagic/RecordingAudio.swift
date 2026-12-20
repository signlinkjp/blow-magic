import AVFoundation
import CoreMedia
import Foundation

/// One block of mixed audio handed to MagicMedia: 44.1 kHz mono 16-bit PCM and its presentation
/// time on the recording's timeline (0 = the moment the recording started).
struct RecordingAudioChunk {
    let samples: [Int16]
    let presentationTime: CMTime
}

/// No.027: captures the app's own effect signal (the AVAudioEngine main-mixer output) and the
/// microphone input, aligns them on the recording clock, mixes them with `AudioMix` and emits
/// PCM chunks for the MP4's AAC audio track.
///
/// The microphone input node is only tapped here: it is never connected to the main mixer or the
/// output node, so the recorded voice cannot loop back to the speaker. The effect signal comes
/// from a tap on the main mixer, i.e. exactly what the player nodes send to the speaker after
/// their per-node volumes (volume slider × effect strength).
final class RecordingAudio {
    static let sampleRate: Double = 44100
    /// 16-bit mono PCM: the layout of the CMSampleBuffers MagicMedia feeds to the writer input.
    static let pcmFormat: AVAudioFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: sampleRate, channels: 1, interleaved: true)!
    static var formatDescription: CMAudioFormatDescription { pcmFormat.formatDescription }

    private struct PCMBlock { var start: Int64; var samples: [Float] }
    private enum Source { case sfx, mic }

    private let engine: AVAudioEngine
    private let started: TimeInterval
    private let emit: (RecordingAudioChunk) -> Void
    private let queue = DispatchQueue(label: "magic.record.mix", qos: .userInitiated)
    private let renderFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: RecordingAudio.sampleRate, channels: 1, interleaved: false)!
    private let chunkFrames = 1024
    /// ~46 ms of headroom so the two taps (mixer and microphone) line up even when one callback
    /// is delivered slightly after the other.
    private let holdbackFrames = 2048
    private var sfxConverter: AVAudioConverter?
    private var micConverter: AVAudioConverter?
    private var sfxBlocks: [PCMBlock] = []
    private var micBlocks: [PCMBlock] = []
    /// Absolute frame index of the next sample to emit; frame 0 is `started`.
    private var nextFrame: Int64 = -1
    private var micEnabled = false
    private var stopped = false
    private var emittedAny = false
    private var sfxTapInstalled = false

    init(engine: AVAudioEngine, started: TimeInterval, emit: @escaping (RecordingAudioChunk) -> Void) {
        self.engine = engine
        self.started = started
        self.emit = emit
    }

    // MARK: Taps

    /// Installs the tap on the engine's main mixer (all effect player nodes sum here). The tap
    /// sees the effects only; the microphone is not connected to the mixer. Returns false when
    /// the mixer has no usable format yet so the caller can retry once the engine is running.
    @discardableResult
    func installSfxTap() -> Bool {
        guard !sfxTapInstalled else { return true }
        let mixer = engine.mainMixerNode
        let format = mixer.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return false }
        mixer.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, time in
            guard let self, let copy = RecordingAudio.copy(buffer) else { return }
            self.queue.async { self.ingest(copy, time: time, source: .sfx) }
        }
        sfxTapInstalled = true
        return true
    }

    /// Tap thread (the shared microphone tap in MagicAudio forwards every buffer here).
    func pushMic(_ buffer: AVAudioPCMBuffer, time: AVAudioTime) {
        guard !stopped else { return }
        guard let copy = RecordingAudio.copy(buffer) else { return }
        queue.async { self.ingest(copy, time: time, source: .mic) }
    }

    func setMicEnabled(_ enabled: Bool) {
        queue.async {
            self.micEnabled = enabled
            if !enabled { self.micBlocks.removeAll() }
        }
    }

    // MARK: Stop / abort

    /// Finishes the stream: emits the remaining frames, removes the mixer tap and calls
    /// `completion` on the mix queue after the last `emit`.
    func stop(completion: @escaping () -> Void) {
        queue.async {
            guard !self.stopped else { completion(); return }
            self.stopped = true
            self.flush()
            self.removeSfxTap()
            completion()
        }
    }

    /// Drops the stream without emitting anything more (writer failure, torn-down screen).
    func abort() {
        queue.async {
            self.stopped = true
            self.sfxBlocks.removeAll()
            self.micBlocks.removeAll()
            self.removeSfxTap()
        }
    }

    private func removeSfxTap() {
        guard sfxTapInstalled else { return }
        sfxTapInstalled = false
        engine.mainMixerNode.removeTap(onBus: 0)
    }

    // MARK: Mix queue

    private func ingest(_ buffer: AVAudioPCMBuffer, time: AVAudioTime, source: Source) {
        guard !stopped else { return }
        if source == .mic && !micEnabled { return }
        guard let samples = convert(buffer, source: source), !samples.isEmpty else { return }
        let host = time.isHostTimeValid
            ? AVAudioTime.seconds(forHostTime: time.hostTime)
            : ProcessInfo.processInfo.systemUptime - Double(buffer.frameLength) / buffer.format.sampleRate
        var frame = Int64(((host - started) * RecordingAudio.sampleRate).rounded())
        var data = samples
        if frame < 0 {
            let drop = Int(min(Int64(data.count), -frame))
            data.removeFirst(drop)
            frame += Int64(drop)
        }
        guard !data.isEmpty else { return }
        // The recording is bounded to 15 s; anything stamped later than 16 s is not part of it.
        guard frame < Int64(RecordingAudio.sampleRate * 16) else { return }
        let block = PCMBlock(start: frame, samples: data)
        if source == .sfx { append(block, to: &sfxBlocks) } else { append(block, to: &micBlocks) }
        if nextFrame < 0 { nextFrame = frame }
        trim(&sfxBlocks)
        trim(&micBlocks)
        pump()
    }

    private func append(_ block: PCMBlock, to blocks: inout [PCMBlock]) {
        guard let last = blocks.last else { blocks.append(block); return }
        let lastEnd = last.start + Int64(last.samples.count)
        if block.start < lastEnd {
            // A one-frame overlap from sample-rate rounding: keep what is already queued.
            let skip = Int(min(Int64(block.samples.count), lastEnd - block.start))
            guard skip < block.samples.count else { return }
            blocks.append(PCMBlock(start: block.start + Int64(skip), samples: Array(block.samples[skip...])))
        } else {
            blocks.append(block)
        }
    }

    private func trim(_ blocks: inout [PCMBlock]) {
        let floor = nextFrame < 0 ? 0 : nextFrame
        while let first = blocks.first, first.start + Int64(first.samples.count) <= floor { blocks.removeFirst() }
        // Safety valve: never queue more than four seconds even if the writer stalls.
        var total = 0
        for block in blocks { total += block.samples.count }
        let limit = Int(RecordingAudio.sampleRate * 4)
        while total > limit, !blocks.isEmpty { total -= blocks.removeFirst().samples.count }
    }

    /// Converts one tap buffer to 44.1 kHz mono Float32. Stateful AVAudioConverters are kept per
    /// source and only used on this serial queue.
    private func convert(_ buffer: AVAudioPCMBuffer, source: Source) -> [Float]? {
        let format = buffer.format
        guard format.sampleRate > 0, format.channelCount > 0 else { return nil }
        if format.commonFormat == .pcmFormatFloat32 && !format.isInterleaved && format.channelCount == 1 && format.sampleRate == RecordingAudio.sampleRate {
            guard let data = buffer.floatChannelData?[0] else { return nil }
            return Array(UnsafeBufferPointer(start: data, count: Int(buffer.frameLength)))
        }
        let existing = source == .sfx ? sfxConverter : micConverter
        let converter: AVAudioConverter
        if let existing, existing.inputFormat == format {
            converter = existing
        } else {
            guard let made = AVAudioConverter(from: format, to: renderFormat) else { return nil }
            converter = made
            if source == .sfx { sfxConverter = made } else { micConverter = made }
        }
        let ratio = renderFormat.sampleRate / format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: renderFormat, frameCapacity: capacity) else { return nil }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, inputStatus in
            if supplied { inputStatus.pointee = .noDataNow; return nil }
            supplied = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, out.frameLength > 0, let data = out.floatChannelData?[0] else { return nil }
        return Array(UnsafeBufferPointer(start: data, count: Int(out.frameLength)))
    }

    private func streamEnd() -> Int64 {
        let sfxEnd = sfxBlocks.last.map { $0.start + Int64($0.samples.count) } ?? 0
        let micEnd = micBlocks.last.map { $0.start + Int64($0.samples.count) } ?? 0
        return max(sfxEnd, micEnd)
    }

    /// Emits full chunks while at least one chunk plus the alignment holdback is queued.
    private func pump() {
        guard !stopped, nextFrame >= 0 else { return }
        let holdback = micEnabled ? Int64(holdbackFrames) : 0
        while streamEnd() - nextFrame >= Int64(chunkFrames) + holdback {
            emitChunk(frames: chunkFrames)
        }
    }

    /// Emits everything still queued (also a partial last chunk) when the recording stops.
    private func flush() {
        if nextFrame >= 0 {
            while true {
                let remaining = streamEnd() - nextFrame
                guard remaining > 0 else { break }
                emitChunk(frames: Int(min(Int64(chunkFrames), remaining)))
            }
        }
        if !emittedAny {
            // Nothing arrived (for example the engine stopped before the first buffer): give the
            // writer one valid silent chunk so the audio track still completes.
            emit(RecordingAudioChunk(samples: AudioMix.silence(count: chunkFrames), presentationTime: .zero))
            emittedAny = true
        }
    }

    private func emitChunk(frames: Int) {
        let start = nextFrame
        let sfx = take(&sfxBlocks, from: start, count: frames)
        let mic = micEnabled ? take(&micBlocks, from: start, count: frames) : [Float](repeating: 0, count: frames)
        var out = [Int16](repeating: 0, count: frames)
        for i in 0..<frames { out[i] = AudioMix.int16(sfx: sfx[i], mic: mic[i]) }
        nextFrame += Int64(frames)
        emittedAny = true
        emit(RecordingAudioChunk(samples: out, presentationTime: CMTime(value: start, timescale: CMTimeScale(RecordingAudio.sampleRate))))
    }

    /// Reads `count` frames starting at absolute frame `start`, consuming the block list. Any
    /// span not covered by a queued block is silence.
    private func take(_ blocks: inout [PCMBlock], from start: Int64, count: Int) -> [Float] {
        var out = [Float](repeating: 0, count: count)
        let end = start + Int64(count)
        while let first = blocks.first {
            let firstEnd = first.start + Int64(first.samples.count)
            if firstEnd <= start { blocks.removeFirst(); continue }
            if first.start >= end { break }
            let from = max(first.start, start), to = min(firstEnd, end)
            let outOffset = Int(from - start), srcOffset = Int(from - first.start), n = Int(to - from)
            for i in 0..<n { out[outOffset + i] = first.samples[srcOffset + i] }
            if to == firstEnd { blocks.removeFirst() }
            else { blocks[0] = PCMBlock(start: to, samples: Array(first.samples[Int(to - first.start)...])) }
        }
        return out
    }

    // MARK: PCM helpers

    /// Copies a tap buffer synchronously: the buffer handed to a tap callback is only valid for
    /// the duration of that callback.
    private static func copy(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard buffer.frameLength > 0,
              let out = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else { return nil }
        out.frameLength = buffer.frameLength
        let channels = Int(buffer.format.channelCount)
        let interleaved = buffer.format.isInterleaved
        let count = interleaved ? Int(buffer.frameLength) * channels : Int(buffer.frameLength)
        let copies = interleaved ? 1 : channels
        if let src = buffer.floatChannelData, let dst = out.floatChannelData {
            for c in 0..<copies { memcpy(dst[c], src[c], count * MemoryLayout<Float>.size) }
        } else if let src = buffer.int16ChannelData, let dst = out.int16ChannelData {
            for c in 0..<copies { memcpy(dst[c], src[c], count * MemoryLayout<Int16>.size) }
        } else if let src = buffer.int32ChannelData, let dst = out.int32ChannelData {
            for c in 0..<copies { memcpy(dst[c], src[c], count * MemoryLayout<Int32>.size) }
        } else {
            return nil
        }
        return out
    }

    /// Wraps mixed PCM in a CMSampleBuffer for the AVAssetWriter audio input (16-bit mono
    /// 44.1 kHz; the writer's output settings encode it as AAC).
    static func makeSampleBuffer(samples: [Int16], presentationTime: CMTime) -> CMSampleBuffer? {
        let frames = samples.count
        guard frames > 0 else { return nil }
        let byteCount = frames * MemoryLayout<Int16>.size
        var block: CMBlockBuffer?
        let created = CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: byteCount, blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: byteCount, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        guard created == kCMBlockBufferNoErr, let block else { return nil }
        let replaced = samples.withUnsafeBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(with: base, blockBuffer: block, offsetIntoDestination: 0, dataLength: byteCount)
        }
        guard replaced == kCMBlockBufferNoErr else { return nil }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(sampleRate)), presentationTimeStamp: presentationTime, decodeTimeStamp: .invalid)
        var sampleSize = MemoryLayout<Int16>.size
        var out: CMSampleBuffer?
        let made = CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: formatDescription, sampleCount: frames, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &sampleSize, sampleBufferOut: &out)
        return made == noErr ? out : nil
    }
}
