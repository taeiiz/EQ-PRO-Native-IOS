// Embedded from EQPro-DSP-Unified v0.4. Local change: maximum cutoff raised from 0.20 to 0.45 x sample rate so a 20 kHz LPF setting stays valid.
import Foundation

/// Selects which stereo channel receives a polarity inversion.
public enum CrossoverChannel: Sendable {
    case left
    case right
}

/// Fourth-order Linkwitz-Riley stereo crossover.
/// Each output is made by cascading two identical Butterworth second-order sections (Q = 1/sqrt(2)).
/// `processInterleaved` writes separate low-pass and high-pass interleaved buffers.
/// Call configuration and processing methods on the same serial audio queue; do not mutate concurrently.
public struct StereoCrossoverDSP: Sendable {
    public private(set) var sampleRate: Float
    public private(set) var frequency: Float
    public private(set) var isBypassed = false
    public private(set) var leftPolarityInverted = false
    public private(set) var rightPolarityInverted = false

    private var lowCoefficients: [BiquadCoefficients]
    private var highCoefficients: [BiquadCoefficients]
    private var lowStates: [[BiquadState]]
    private var highStates: [[BiquadState]]

    public init(sampleRate: Float, frequency: Float = 1_000) {
        let safeRate = sampleRate.isFinite ? max(sampleRate, 8_000) : 48_000
        self.sampleRate = safeRate
        self.frequency = Self.clampFrequency(frequency, sampleRate: safeRate)
        let low = BiquadCoefficients.butterworth(sampleRate: safeRate, frequency: self.frequency, type: .lowPass)
        let high = BiquadCoefficients.butterworth(sampleRate: safeRate, frequency: self.frequency, type: .highPass)
        self.lowCoefficients = [low, low]
        self.highCoefficients = [high, high]
        self.lowStates = Array(repeating: Array(repeating: BiquadState(), count: 2), count: 2)
        self.highStates = Array(repeating: Array(repeating: BiquadState(), count: 2), count: 2)
    }

    public mutating func setFrequency(_ newFrequency: Float) {
        guard newFrequency.isFinite else { return }
        let bounded = Self.clampFrequency(newFrequency, sampleRate: sampleRate)
        guard abs(bounded - frequency) > 0.01 else { return }
        frequency = bounded
        rebuildFilters()
    }

    public mutating func setSampleRate(_ newRate: Float) {
        guard newRate.isFinite, newRate >= 8_000, abs(newRate - sampleRate) > 0.5 else { return }
        sampleRate = newRate
        frequency = Self.clampFrequency(frequency, sampleRate: newRate)
        rebuildFilters()
    }

    public mutating func setBypassed(_ bypassed: Bool) { isBypassed = bypassed }

    public mutating func setPolarityInverted(_ inverted: Bool, channel: CrossoverChannel) {
        switch channel {
        case .left: leftPolarityInverted = inverted
        case .right: rightPolarityInverted = inverted
        }
    }

    public mutating func reset() {
        leftPolarityInverted = false
        rightPolarityInverted = false
        isBypassed = false
        clearHistory()
    }

    /// Processes the first two channels of an interleaved Float32 input.
    /// Output arrays must have at least `frameCount * channelCount` elements.
    /// Mono is supported. Channels after the first two are copied to both outputs unchanged.
    public mutating func processInterleaved(
        _ input: UnsafeBufferPointer<Float>,
        lowOutput: UnsafeMutableBufferPointer<Float>,
        highOutput: UnsafeMutableBufferPointer<Float>,
        frameCount: Int,
        channelCount: Int
    ) {
        let required = frameCount > 0 && channelCount > 0 ? frameCount * channelCount : 0
        guard frameCount > 0, channelCount > 0,
              input.count >= required, lowOutput.count >= required, highOutput.count >= required else { return }

        if isBypassed {
            for i in 0..<required { lowOutput[i] = input[i]; highOutput[i] = 0 }
            return
        }

        for frame in 0..<frameCount {
            let base = frame * channelCount
            let processedChannels = min(channelCount, 2)
            for channel in 0..<processedChannels {
                let polarity: Float
                if channel == 0 { polarity = leftPolarityInverted ? -1 : 1 }
                else { polarity = rightPolarityInverted ? -1 : 1 }
                var low = input[base + channel]
                var high = low
                for section in 0..<2 {
                    low = lowStates[channel][section].process(low, coefficients: lowCoefficients[section])
                    high = highStates[channel][section].process(high, coefficients: highCoefficients[section])
                }
                lowOutput[base + channel] = low * polarity
                highOutput[base + channel] = high * polarity
            }
            if channelCount > 2 {
                for channel in 2..<channelCount {
                    lowOutput[base + channel] = input[base + channel]
                    highOutput[base + channel] = 0
                }
            }
        }
    }

    private static func clampFrequency(_ value: Float, sampleRate: Float) -> Float {
        min(max(value, 20), sampleRate * 0.45)
    }

    private mutating func rebuildFilters() {
        let low = BiquadCoefficients.butterworth(sampleRate: sampleRate, frequency: frequency, type: .lowPass)
        let high = BiquadCoefficients.butterworth(sampleRate: sampleRate, frequency: frequency, type: .highPass)
        lowCoefficients = [low, low]
        highCoefficients = [high, high]
        clearHistory()
    }

    private mutating func clearHistory() {
        lowStates = Array(repeating: Array(repeating: BiquadState(), count: 2), count: 2)
        highStates = Array(repeating: Array(repeating: BiquadState(), count: 2), count: 2)
    }
}

private enum FilterType { case lowPass, highPass }

private struct BiquadCoefficients: Sendable {
    let b0: Float, b1: Float, b2: Float
    let a1: Float, a2: Float

    static func butterworth(sampleRate: Float, frequency: Float, type: FilterType) -> BiquadCoefficients {
        let omega = 2 * Float.pi * min(max(frequency, 1), sampleRate * 0.45) / sampleRate
        let cosine = cos(omega)
        let sine = sin(omega)
        let alpha = sine / (2 * 0.70710678)
        let a0 = 1 + alpha
        switch type {
        case .lowPass:
            return BiquadCoefficients(b0: ((1 - cosine) * 0.5) / a0,
                                      b1: (1 - cosine) / a0,
                                      b2: ((1 - cosine) * 0.5) / a0,
                                      a1: (-2 * cosine) / a0,
                                      a2: (1 - alpha) / a0)
        case .highPass:
            return BiquadCoefficients(b0: ((1 + cosine) * 0.5) / a0,
                                      b1: (-(1 + cosine)) / a0,
                                      b2: ((1 + cosine) * 0.5) / a0,
                                      a1: (-2 * cosine) / a0,
                                      a2: (1 - alpha) / a0)
        }
    }
}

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
