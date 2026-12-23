// Embedded from EQPro-DSP-Unified v0.4. Local change: filter history is kept when one band's gain changes (avoids clicks while dragging a slider).
import Foundation

/// The channel whose graphic-EQ gains are being edited.
public enum EQChannel: Sendable {
    case left
    case right
}

/// A single peaking-EQ band's user-facing settings.
public struct EQBand: Codable, Equatable, Sendable {
    public let frequency: Float
    public var gainDB: Float
    public var q: Float

    public init(frequency: Float, gainDB: Float = 0, q: Float = 4.318) {
        self.frequency = frequency
        self.gainDB = min(max(gainDB, -12), 12)
        self.q = min(max(q, 0.1), 18)
    }
}

/// Independent two-channel peaking EQ core.
///
/// Real-time contract:
/// - `processInterleaved` performs no intentional heap allocation and takes no lock.
/// - Call control methods (`setGain`, `setLinked`, `copy`, `reset`, `setSampleRate`,
///   `setBypassed`) on the same serial audio/render queue that calls `processInterleaved`,
///   or stop rendering while changing settings. Do not mutate this value concurrently.
/// - For interleaved buffers with more than two channels, channels 0 and 1 are processed;
///   additional channels are left untouched. Mono buffers use the left-channel EQ.
public struct StereoEQDSP: Sendable {
    public static let standard31Frequencies: [Float] = [
        20, 25, 31.5, 40, 50, 63, 80, 100, 125, 160, 200, 250, 315, 400, 500,
        630, 800, 1_000, 1_250, 1_600, 2_000, 2_500, 3_150, 4_000, 5_000,
        6_300, 8_000, 10_000, 12_500, 16_000, 20_000
    ]

    public private(set) var sampleRate: Float
    public private(set) var isLinked = false
    public private(set) var isBypassed = false
    public private(set) var leftBands: [EQBand]
    public private(set) var rightBands: [EQBand]

    private var leftCoefficients: [BiquadCoefficients]
    private var rightCoefficients: [BiquadCoefficients]
    private var leftStates: [BiquadState]
    private var rightStates: [BiquadState]

    public init(sampleRate: Float, frequencies: [Float] = StereoEQDSP.standard31Frequencies) {
        let safeRate = sampleRate.isFinite ? max(sampleRate, 8_000) : 48_000
        self.sampleRate = safeRate
        let cleanFrequencies = frequencies.filter { $0.isFinite && $0 > 0 && $0 < safeRate * 0.45 }
        let selected = cleanFrequencies.isEmpty ? [1_000] : cleanFrequencies
        let bands = selected.map { EQBand(frequency: $0) }
        self.leftBands = bands
        self.rightBands = bands
        self.leftCoefficients = bands.map { BiquadCoefficients.peaking(sampleRate: safeRate, band: $0) }
        self.rightCoefficients = bands.map { BiquadCoefficients.peaking(sampleRate: safeRate, band: $0) }
        self.leftStates = Array(repeating: BiquadState(), count: bands.count)
        self.rightStates = Array(repeating: BiquadState(), count: bands.count)
    }

    public var bandCount: Int { leftBands.count }

    /// Change one band's gain. Values are clamped to ±12 dB.
    public mutating func setGain(_ gainDB: Float, at index: Int, channel: EQChannel) {
        guard leftBands.indices.contains(index), gainDB.isFinite else { return }
        let bounded = min(max(gainDB, -12), 12)
        switch channel {
        case .left:
            leftBands[index].gainDB = bounded
            rebuildCoefficient(at: index, channel: .left)
            if isLinked {
                rightBands[index].gainDB = bounded
                rebuildCoefficient(at: index, channel: .right)
            }
        case .right:
            rightBands[index].gainDB = bounded
            rebuildCoefficient(at: index, channel: .right)
            if isLinked {
                leftBands[index].gainDB = bounded
                rebuildCoefficient(at: index, channel: .left)
            }
        }
    }

    /// Enable linking. Enabling copies LEFT settings to RIGHT; disabling preserves both.
    public mutating func setLinked(_ linked: Bool) {
        guard linked != isLinked else { return }
        isLinked = linked
        if linked { copy(from: .left, to: .right) }
    }

    public mutating func copy(from source: EQChannel, to destination: EQChannel) {
        guard source != destination else { return }
        switch (source, destination) {
        case (.left, .right):
            rightBands = leftBands
            rightCoefficients = leftBands.map { .peaking(sampleRate: sampleRate, band: $0) }
            rightStates = Array(repeating: BiquadState(), count: rightBands.count)
        case (.right, .left):
            leftBands = rightBands
            leftCoefficients = rightBands.map { .peaking(sampleRate: sampleRate, band: $0) }
            leftStates = Array(repeating: BiquadState(), count: leftBands.count)
        default:
            break
        }
    }

    public mutating func reset(channel: EQChannel? = nil) {
        switch channel {
        case .left?: setAllGains(to: 0, channel: .left)
        case .right?: setAllGains(to: 0, channel: .right)
        case nil:
            setAllGains(to: 0, channel: .left)
            setAllGains(to: 0, channel: .right)
        }
    }

    public mutating func setBypassed(_ bypassed: Bool) { isBypassed = bypassed }

    /// Update the rate after an audio-route change. Filter history is cleared safely.
    public mutating func setSampleRate(_ newRate: Float) {
        guard newRate.isFinite, newRate >= 8_000, abs(newRate - sampleRate) > 0.5 else { return }
        sampleRate = newRate
        leftCoefficients = leftBands.map { .peaking(sampleRate: newRate, band: $0) }
        rightCoefficients = rightBands.map { .peaking(sampleRate: newRate, band: $0) }
        leftStates = Array(repeating: BiquadState(), count: leftBands.count)
        rightStates = Array(repeating: BiquadState(), count: rightBands.count)
    }

    /// Process interleaved Float32 audio in place. `frameCount` is the number of frames,
    /// not the number of samples. Returns immediately for invalid buffer arguments.
    public mutating func processInterleaved(
        _ samples: UnsafeMutableBufferPointer<Float>,
        frameCount: Int,
        channelCount: Int
    ) {
        guard !isBypassed, frameCount > 0, channelCount > 0,
              samples.count >= frameCount * channelCount else { return }

        if channelCount == 1 {
            for frame in 0..<frameCount {
                var value = samples[frame]
                for band in leftCoefficients.indices {
                    value = leftStates[band].process(value, coefficients: leftCoefficients[band])
                }
                samples[frame] = value
            }
            return
        }

        for frame in 0..<frameCount {
            let base = frame * channelCount
            var left = samples[base]
            var right = samples[base + 1]
            for band in leftCoefficients.indices {
                left = leftStates[band].process(left, coefficients: leftCoefficients[band])
                right = rightStates[band].process(right, coefficients: rightCoefficients[band])
            }
            samples[base] = left
            samples[base + 1] = right
        }
    }

    private mutating func setAllGains(to gain: Float, channel: EQChannel) {
        for index in leftBands.indices { setGain(gain, at: index, channel: channel) }
    }

    private mutating func rebuildCoefficient(at index: Int, channel: EQChannel) {
        switch channel {
        case .left:
            leftCoefficients[index] = .peaking(sampleRate: sampleRate, band: leftBands[index])
        case .right:
            rightCoefficients[index] = .peaking(sampleRate: sampleRate, band: rightBands[index])
        }
    }
}

private struct BiquadCoefficients: Sendable {
    let b0: Float, b1: Float, b2: Float
    let a1: Float, a2: Float

    static func peaking(sampleRate: Float, band: EQBand) -> BiquadCoefficients {
        let frequency = min(max(band.frequency, 1), sampleRate * 0.45)
        let q = max(band.q, 0.1)
        let amplitude = pow(10, band.gainDB / 40)
        let omega = 2 * Float.pi * frequency / sampleRate
        let cosine = cos(omega)
        let alpha = sin(omega) / (2 * q)
        let a0 = 1 + alpha / amplitude
        return BiquadCoefficients(
            b0: (1 + alpha * amplitude) / a0,
            b1: (-2 * cosine) / a0,
            b2: (1 - alpha * amplitude) / a0,
            a1: (-2 * cosine) / a0,
            a2: (1 - alpha / amplitude) / a0
        )
    }
}

/// Direct Form II Transposed state; one independent state per channel and band.
private struct BiquadState: Sendable {
    var z1: Float = 0
    var z2: Float = 0

    mutating func process(_ input: Float, coefficients c: BiquadCoefficients) -> Float {
        let output = c.b0 * input + z1
        z1 = c.b1 * input - c.a1 * output + z2
        z2 = c.b2 * input - c.a2 * output
        return output.isFinite ? output : 0
    }
}
