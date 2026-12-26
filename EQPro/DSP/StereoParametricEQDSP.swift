// Embedded from EQPro-DSP-Unified v0.4. Local change: filter history is kept when a band's settings change (avoids clicks while dragging).
import Foundation

/// Four-band stereo parametric EQ settings. Each channel owns independent frequency,
/// gain and Q values. Frequencies are clamped below Nyquist for the active sample rate.
public struct ParametricEQBand: Codable, Equatable, Sendable {
    public var frequency: Float
    public var gainDB: Float
    public var q: Float
    public var isEnabled: Bool

    public init(frequency: Float, gainDB: Float = 0, q: Float = 1, isEnabled: Bool = true) {
        self.frequency = frequency.isFinite ? max(20, frequency) : 1_000
        self.gainDB = gainDB.isFinite ? min(max(gainDB, -18), 18) : 0
        self.q = q.isFinite ? min(max(q, 0.1), 18) : 1
        self.isEnabled = isEnabled
    }
}

/// Four-band P1-P4 peaking EQ with independent L/R filter coefficients and histories.
/// Call configuration and render methods on the same serial audio queue, or stop rendering
/// while changing settings. The render method performs no intentional heap allocation or locking.
public struct StereoParametricEQDSP: Sendable {
    public static let defaultFrequencies: [Float] = [80, 250, 1_000, 8_000]

    public private(set) var sampleRate: Float
    public private(set) var isLinked = false
    public private(set) var isBypassed = false
    public private(set) var leftBands: [ParametricEQBand]
    public private(set) var rightBands: [ParametricEQBand]

    private var leftCoefficients: [Coefficients]
    private var rightCoefficients: [Coefficients]
    private var leftStates: [State]
    private var rightStates: [State]

    public init(sampleRate: Float, bands: [ParametricEQBand]? = nil) {
        let rate = sampleRate.isFinite ? max(sampleRate, 8_000) : 48_000
        let source = bands ?? Self.defaultFrequencies.map { ParametricEQBand(frequency: $0) }
        let normalized = Array(source.prefix(4)).map { Self.normalized($0, sampleRate: rate) }
        let selected = normalized.isEmpty ? [ParametricEQBand(frequency: 1_000)] : normalized
        self.sampleRate = rate
        self.leftBands = selected
        self.rightBands = selected
        self.leftCoefficients = selected.map { Coefficients.peaking(sampleRate: rate, band: $0) }
        self.rightCoefficients = selected.map { Coefficients.peaking(sampleRate: rate, band: $0) }
        self.leftStates = Array(repeating: State(), count: selected.count)
        self.rightStates = Array(repeating: State(), count: selected.count)
    }

    public var bandCount: Int { leftBands.count }

    public mutating func setBand(_ band: ParametricEQBand, at index: Int, channel: EQChannel) {
        guard leftBands.indices.contains(index) else { return }
        let value = Self.normalized(band, sampleRate: sampleRate)
        switch channel {
        case .left:
            leftBands[index] = value
            leftCoefficients[index] = .peaking(sampleRate: sampleRate, band: value)
            if isLinked {
                rightBands[index] = value
                rightCoefficients[index] = .peaking(sampleRate: sampleRate, band: value)
            }
        case .right:
            rightBands[index] = value
            rightCoefficients[index] = .peaking(sampleRate: sampleRate, band: value)
            if isLinked {
                leftBands[index] = value
                leftCoefficients[index] = .peaking(sampleRate: sampleRate, band: value)
            }
        }
    }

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
            rightStates = Array(repeating: State(), count: rightBands.count)
        case (.right, .left):
            leftBands = rightBands
            leftCoefficients = rightBands.map { .peaking(sampleRate: sampleRate, band: $0) }
            leftStates = Array(repeating: State(), count: leftBands.count)
        default: break
        }
    }

    public mutating func setBypassed(_ bypassed: Bool) { isBypassed = bypassed }

    public mutating func reset(channel: EQChannel? = nil) {
        switch channel {
        case .left?:
            for i in leftBands.indices { var b = leftBands[i]; b.gainDB = 0; setBand(b, at: i, channel: .left) }
        case .right?:
            for i in rightBands.indices { var b = rightBands[i]; b.gainDB = 0; setBand(b, at: i, channel: .right) }
        case nil:
            reset(channel: .left); reset(channel: .right)
        }
    }

    public mutating func setSampleRate(_ newRate: Float) {
        guard newRate.isFinite, newRate >= 8_000, abs(newRate - sampleRate) > 0.5 else { return }
        sampleRate = newRate
        leftBands = leftBands.map { Self.normalized($0, sampleRate: newRate) }
        rightBands = rightBands.map { Self.normalized($0, sampleRate: newRate) }
        leftCoefficients = leftBands.map { .peaking(sampleRate: newRate, band: $0) }
        rightCoefficients = rightBands.map { .peaking(sampleRate: newRate, band: $0) }
        leftStates = Array(repeating: State(), count: leftBands.count)
        rightStates = Array(repeating: State(), count: rightBands.count)
    }

    /// In-place interleaved Float32 processing. Channels beyond L/R pass through unchanged.
    public mutating func processInterleaved(_ samples: UnsafeMutableBufferPointer<Float>, frameCount: Int, channelCount: Int) {
        guard !isBypassed, frameCount > 0, channelCount > 0,
              frameCount <= samples.count / channelCount else { return }
        if channelCount == 1 {
            for frame in 0..<frameCount {
                var x = samples[frame]
                for band in leftCoefficients.indices where leftBands[band].isEnabled {
                    x = leftStates[band].process(x, c: leftCoefficients[band])
                }
                samples[frame] = x
            }
            return
        }
        for frame in 0..<frameCount {
            let base = frame * channelCount
            var l = samples[base], r = samples[base + 1]
            for band in leftCoefficients.indices {
                if leftBands[band].isEnabled { l = leftStates[band].process(l, c: leftCoefficients[band]) }
                if rightBands[band].isEnabled { r = rightStates[band].process(r, c: rightCoefficients[band]) }
            }
            samples[base] = l; samples[base + 1] = r
        }
    }

    /// Returns the theoretical magnitude response in dB for graph rendering.
    public func responseDB(frequency: Float, channel: EQChannel) -> Float {
        guard frequency.isFinite, frequency > 0, frequency < sampleRate * 0.5 else { return 0 }
        let bands = channel == .left ? leftBands : rightBands
        var magnitudeSquared: Float = 1
        for band in bands where band.isEnabled {
            let c = Coefficients.peaking(sampleRate: sampleRate, band: band)
            let w = 2 * Float.pi * frequency / sampleRate
            let c1 = cos(w), s1 = sin(w), c2 = cos(2 * w), s2 = sin(2 * w)
            let nr = c.b0 + c.b1 * c1 + c.b2 * c2
            let ni = -c.b1 * s1 - c.b2 * s2
            let dr = 1 + c.a1 * c1 + c.a2 * c2
            let di = -c.a1 * s1 - c.a2 * s2
            let numerator = nr * nr + ni * ni
            let denominator = max(dr * dr + di * di, 1e-20)
            magnitudeSquared *= numerator / denominator
        }
        return 10 * log10(max(magnitudeSquared, 1e-20))
    }

    private static func normalized(_ band: ParametricEQBand, sampleRate: Float) -> ParametricEQBand {
        ParametricEQBand(frequency: min(max(band.frequency, 20), sampleRate * 0.45),
                         gainDB: band.gainDB, q: band.q, isEnabled: band.isEnabled)
    }
}

private struct Coefficients: Sendable {
    let b0: Float, b1: Float, b2: Float, a1: Float, a2: Float
    static func peaking(sampleRate: Float, band: ParametricEQBand) -> Coefficients {
        let f = min(max(band.frequency, 1), sampleRate * 0.45)
        let a = pow(10, band.gainDB / 40)
        let w = 2 * Float.pi * f / sampleRate
        let alpha = sin(w) / (2 * max(band.q, 0.1))
        let cosine = cos(w)
        let a0 = 1 + alpha / a
        return Coefficients(b0: (1 + alpha * a) / a0, b1: (-2 * cosine) / a0,
                            b2: (1 - alpha * a) / a0, a1: (-2 * cosine) / a0,
                            a2: (1 - alpha / a) / a0)
    }
}

private struct State: Sendable {
    var z1: Float = 0, z2: Float = 0
    mutating func process(_ x: Float, c: Coefficients) -> Float {
        let y = c.b0 * x + z1
        z1 = c.b1 * x - c.a1 * y + z2
        z2 = c.b2 * x - c.a2 * y
        return y.isFinite ? y : 0
    }
}
