import Foundation
// MARK: - Control → render commands

/// Small value-type commands. The UI thread posts them; the render thread applies them,
/// so every DSP struct is only ever mutated on the render thread.
enum DSPCommand {
    case graphicGain(index: Int, gainDB: Float, channel: EQChannel)
    case graphicLinked(Bool)
    case graphicBypassed(Bool)
    case paramBand(index: Int, frequency: Float, gainDB: Float, q: Float, right: Bool)
    case paramLinked(Bool)
    case paramBypassed(Bool)
    case crossover(hpf: Float, lpf: Float, hpfActive: Bool, lpfActive: Bool)
    case crossoverBypassed(Bool)
    case polarity(left: Bool, right: Bool)
    case outputGainDB(Float)
    /// 0 stereo, 1 mono (L+R), 2 side (L-R), 3 left only, 4 right only
    case listenMode(Int)
    /// SOLO frequency (0 = none), MUTE mask over the 31 EQ bands, width 0 narrow / 1 normal / 2 wide
    case monitor(solo: Float, muteMask: UInt32, width: Int, soloGainDB: Float = 0)
}

/// Lock-protected mailbox. `post` runs on any non-render thread. `drain` runs on the render
/// thread and uses try-lock: if the lock is busy it skips this block and applies the commands
/// on the next one, so the render thread never waits.
final class DSPCommandMailbox: @unchecked Sendable {
    static let shared = DSPCommandMailbox()

    private let lock: UnsafeMutablePointer<os_unfair_lock_s>
    private var pending: [DSPCommand] = []

    private init() {
        lock = .allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock_s())
        pending.reserveCapacity(512)
    }

    func post(_ command: DSPCommand) {
        os_unfair_lock_lock(lock)
        pending.append(command)
        os_unfair_lock_unlock(lock)
    }

    /// Swaps the pending list with `scratch` (an empty array that already has capacity).
    @discardableResult
    func drain(into scratch: inout [DSPCommand]) -> Bool {
        guard os_unfair_lock_trylock(lock) else { return false }
        swap(&pending, &scratch)
        os_unfair_lock_unlock(lock)
        return true
    }
}

// MARK: - Render core

/// Owns the DSP state. All mutation happens inside `process`, on the render thread.
final class StereoDSPRenderer {
    private let mailbox = DSPCommandMailbox.shared
    private var commands: [DSPCommand] = []

    private var graphic = StereoEQDSP(sampleRate: 48_000)
    private var parametric = StereoParametricEQDSP(sampleRate: 48_000)
    private var monitor = MonitorFilterDSP(sampleRate: 48_000)
    private var highPass = StereoCrossoverDSP(sampleRate: 48_000, frequency: 20)
    private var lowPass = StereoCrossoverDSP(sampleRate: 48_000, frequency: 20_000)

    private var crossoverBypassed = true
    private var hpfActive = false
    private var lpfActive = false
    private var currentGain: Float = 1
    private var targetGain: Float = 1
    private var polarityLeft: Float = 1
    private var polarityRight: Float = 1
    private var listenMode = 0

    private var scratchA: UnsafeMutablePointer<Float>?
    private var scratchB: UnsafeMutablePointer<Float>?
    private var scratchC: UnsafeMutablePointer<Float>?
    private var capacity = 0

    init() {
        commands.reserveCapacity(512)
        graphic.setLinked(true)
        parametric.setLinked(true)
        graphic.setBypassed(true)
        parametric.setBypassed(true)
    }

    deinit { freeScratch() }

    /// Called from `allocateRenderResources` (not from the render thread).
    func prepare(sampleRate: Double, maximumFrames: Int) {
        freeScratch()
        capacity = max(maximumFrames, 1) * 2
        scratchA = .allocate(capacity: capacity)
        scratchB = .allocate(capacity: capacity)
        scratchC = .allocate(capacity: capacity)
        scratchA?.initialize(repeating: 0, count: capacity)
        scratchB?.initialize(repeating: 0, count: capacity)
        scratchC?.initialize(repeating: 0, count: capacity)
        let rate = Float(sampleRate)
        graphic.setSampleRate(rate)
        parametric.setSampleRate(rate)
        highPass.setSampleRate(rate)
        lowPass.setSampleRate(rate)
        monitor.setSampleRate(rate)
    }

    func releaseResources() { freeScratch() }

    private func freeScratch() {
        scratchA?.deallocate(); scratchB?.deallocate(); scratchC?.deallocate()
        scratchA = nil; scratchB = nil; scratchC = nil
        capacity = 0
    }

    private func apply(_ command: DSPCommand) {
        switch command {
        case let .graphicGain(index, gainDB, channel):
            graphic.setGain(gainDB, at: index, channel: channel)
        case let .graphicLinked(linked):
            graphic.setLinked(linked)
        case let .graphicBypassed(value):
            graphic.setBypassed(value)
        case let .paramBand(index, frequency, gainDB, q, right):
            let band = ParametricEQBand(frequency: frequency, gainDB: gainDB, q: q)
            parametric.setBand(band, at: index, channel: right ? .right : .left)
        case let .paramLinked(linked):
            parametric.setLinked(linked)
        case let .paramBypassed(value):
            parametric.setBypassed(value)
        case let .crossover(hpf, lpf, hpfOn, lpfOn):
            highPass.setFrequency(hpf)
            lowPass.setFrequency(lpf)
            hpfActive = hpfOn
            lpfActive = lpfOn
        case let .crossoverBypassed(value):
            crossoverBypassed = value
        case let .polarity(left, right):
            polarityLeft = left ? -1 : 1
            polarityRight = right ? -1 : 1
        case let .outputGainDB(db):
            targetGain = powf(10, db / 20)
        case let .listenMode(mode):
            listenMode = mode
        case let .monitor(solo, muteMask, width, soloGainDB):
            monitor.configure(soloFrequency: solo, muteMask: muteMask, width: width, soloGainDB: soloGainDB)
        }
    }

    /// Processes the buffers in place. Supports non-interleaved (one buffer per channel)
    /// and interleaved layouts. Only the first two channels are processed.
    func process(_ list: UnsafeMutablePointer<AudioBufferList>, frameCount: Int) {
        guard let a = scratchA, let b = scratchB, let c = scratchC, frameCount > 0 else { return }

        if mailbox.drain(into: &commands) {
            for command in commands { apply(command) }
            commands.removeAll(keepingCapacity: true)
        }

        let buffers = UnsafeMutableAudioBufferListPointer(list)
        guard buffers.count > 0 else { return }

        let interleavedInput = buffers.count == 1 && Int(buffers[0].mNumberChannels) >= 2
        let channels = interleavedInput ? 2 : min(buffers.count, 2)
        let samples = frameCount * channels
        guard samples <= capacity else { return }

        // 1) Gather into interleaved scratch A.
        if interleavedInput {
            guard let data = buffers[0].mData?.assumingMemoryBound(to: Float.self) else { return }
            let stride = Int(buffers[0].mNumberChannels)
            for frame in 0..<frameCount {
                a[frame * 2] = data[frame * stride]
                a[frame * 2 + 1] = data[frame * stride + 1]
            }
        } else {
            for channel in 0..<channels {
                guard let data = buffers[channel].mData?.assumingMemoryBound(to: Float.self) else { return }
                for frame in 0..<frameCount { a[frame * channels + channel] = data[frame] }
            }
        }

        // 2) DSP chain: Graphic EQ → Parametric EQ → LR4 HPF → LR4 LPF → output gain.
        graphic.processInterleaved(UnsafeMutableBufferPointer(start: a, count: samples),
                                   frameCount: frameCount, channelCount: channels)
        parametric.processInterleaved(UnsafeMutableBufferPointer(start: a, count: samples),
                                      frameCount: frameCount, channelCount: channels)

        var result = a
        if !crossoverBypassed {
            if hpfActive {
                highPass.processInterleaved(UnsafeBufferPointer(start: a, count: samples),
                                            lowOutput: UnsafeMutableBufferPointer(start: b, count: samples),
                                            highOutput: UnsafeMutableBufferPointer(start: c, count: samples),
                                            frameCount: frameCount, channelCount: channels)
                result = c
            }
            if lpfActive {
                lowPass.processInterleaved(UnsafeBufferPointer(start: result, count: samples),
                                           lowOutput: UnsafeMutableBufferPointer(start: result == c ? a : c, count: samples),
                                           highOutput: UnsafeMutableBufferPointer(start: b, count: samples),
                                           frameCount: frameCount, channelCount: channels)
                result = (result == c) ? a : c
            }
        }

        // Monitoring tools: SOLO / MUTE of chosen EQ frequencies (listening only).
        if monitor.isActive {
            monitor.processInterleaved(UnsafeMutableBufferPointer(start: result, count: samples),
                                       frameCount: frameCount, channelCount: channels)
        }

        // 3) Output gain, ramped across the block to avoid zipper noise.
        let start = currentGain
        let end = targetGain
        if start != 1 || end != 1 || polarityLeft != 1 || polarityRight != 1 {
            let step = (end - start) / Float(frameCount)
            var g = start
            for frame in 0..<frameCount {
                g += step
                result[frame * channels] *= g * polarityLeft
                if channels > 1 { result[frame * channels + 1] *= g * polarityRight }
            }
        }
        currentGain = end

        // Monitor mode (listen only; changes what you hear, not the saved EQ).
        if listenMode != 0 && channels == 2 {
            for frame in 0..<frameCount {
                let left = result[frame * 2]
                let right = result[frame * 2 + 1]
                let outLeft: Float
                let outRight: Float
                switch listenMode {
                case 1: outLeft = (left + right) * 0.5; outRight = outLeft
                case 2: outLeft = (left - right) * 0.5; outRight = outLeft
                case 3: outLeft = left; outRight = left           // left sent to both speakers
                case 4: outLeft = right; outRight = right         // right sent to both speakers
                case 5: outLeft = left; outRight = 0              // left channel only, right speaker silent
                default: outLeft = 0; outRight = right            // right channel only, left speaker silent
                }
                result[frame * 2] = outLeft
                result[frame * 2 + 1] = outRight
            }
        }

        // 4) Scatter back to the host buffers.
        if interleavedInput {
            guard let data = buffers[0].mData?.assumingMemoryBound(to: Float.self) else { return }
            let stride = Int(buffers[0].mNumberChannels)
            for frame in 0..<frameCount {
                data[frame * stride] = result[frame * 2]
                data[frame * stride + 1] = result[frame * 2 + 1]
            }
        } else {
            for channel in 0..<channels {
                guard let data = buffers[channel].mData?.assumingMemoryBound(to: Float.self) else { return }
                for frame in 0..<frameCount { data[frame] = result[frame * channels + channel] }
            }
        }
    }
}

