import Foundation

/// Monitoring tools for the graphic EQ: SOLO listens to one frequency only (band-pass) and
/// MUTE removes chosen frequencies (notch). They change what you hear, not the saved EQ.
/// Math is done in Double so low frequencies stay clean; each filter is two cascaded
/// RBJ biquads (4th order) for a steeper skirt.
public struct MonitorFilterDSP: Sendable {
    /// Quality factor for the three width choices: narrow, normal (about 1/3 octave), wide.
    public static let widthQ: [Double] = [8.6, 4.318, 1.4]

    private struct Biquad: Sendable {
        var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0
        /// Identity (kind, frequency, Q) so history is only reused by the very same filter.
        var kind = 0
        var frequency = 0.0
        var q = 0.0
        var left = (z1: 0.0, z2: 0.0)
        var right = (z1: 0.0, z2: 0.0)

        mutating func process(_ x: Double, channel: Int) -> Double {
            if channel == 0 {
                let y = b0 * x + left.z1
                left.z1 = b1 * x - a1 * y + left.z2
                left.z2 = b2 * x - a2 * y
                return y
            }
            let y = b0 * x + right.z1
            right.z1 = b1 * x - a1 * y + right.z2
            right.z2 = b2 * x - a2 * y
            return y
        }
    }

    private var sampleRate: Double
    private var soloStages: [Biquad] = []
    private var muteStages: [Biquad] = []
    private var soloFrequency: Float = 0
    private var muteMask: UInt32 = 0
    private var width = 1
    private var soloGain = 1.0

    public private(set) var isActive = false

    public init(sampleRate: Float) {
        self.sampleRate = Double(max(sampleRate, 8000))
    }

    public mutating func setSampleRate(_ rate: Float) {
        sampleRate = Double(max(rate, 8000))
        rebuild(resetStates: true)
    }

    /// `soloFrequency` 0 means no solo. Bit i of `muteMask` mutes band i of the 31-band EQ.
    public mutating func configure(soloFrequency: Float, muteMask: UInt32, width: Int, soloGainDB: Float = 0) {
        soloGain = pow(10.0, Double(max(0, min(30, soloGainDB))) / 20.0)
        let clampedWidth = min(max(width, 0), Self.widthQ.count - 1)
        let changed = soloFrequency != self.soloFrequency || muteMask != self.muteMask || clampedWidth != self.width
        self.soloFrequency = soloFrequency
        self.muteMask = muteMask
        self.width = clampedWidth
        if changed { rebuild(resetStates: false) }
    }

    private mutating func rebuild(resetStates: Bool) {
        let q = Self.widthQ[width]
        let limit = sampleRate * 0.45
        var newSolo: [Biquad] = []
        if soloFrequency > 0, Double(soloFrequency) < limit {
            for _ in 0..<2 { newSolo.append(Self.bandPass(frequency: Double(soloFrequency), q: q, sampleRate: sampleRate)) }
        }
        var newMute: [Biquad] = []
        let frequencies = StereoEQDSP.standard31Frequencies
        for index in 0..<min(32, frequencies.count) where muteMask & (UInt32(1) << UInt32(index)) != 0 {
            let f = Double(frequencies[index])
            if f < limit {
                for _ in 0..<2 { newMute.append(Self.notch(frequency: f, q: q, sampleRate: sampleRate)) }
            }
        }
        // History is carried over only between identical filters (same kind, frequency and Q).
        // Moving it to a different filter would inject a large transient.
        if !resetStates {
            Self.inherit(&newSolo, from: soloStages)
            Self.inherit(&newMute, from: muteStages)
        }
        soloStages = newSolo
        muteStages = newMute
        isActive = !soloStages.isEmpty || !muteStages.isEmpty
    }

    /// Linear up to 0.8, then rounds smoothly toward 1.0 (never exceeds full scale).
    static func softClip(_ x: Double) -> Double {
        let knee = 0.8
        let a = abs(x)
        if a <= knee { return x }
        let y = knee + (1 - knee) * tanh((a - knee) / (1 - knee))
        return x < 0 ? -y : y
    }

    private static func inherit(_ new: inout [Biquad], from old: [Biquad]) {
        var used = [Bool](repeating: false, count: old.count)
        for i in 0..<new.count {
            for j in 0..<old.count where !used[j]
                && old[j].kind == new[i].kind && old[j].frequency == new[i].frequency && old[j].q == new[i].q {
                new[i].left = old[j].left
                new[i].right = old[j].right
                used[j] = true
                break
            }
        }
    }

    private static func bandPass(frequency: Double, q: Double, sampleRate: Double) -> Biquad {
        let w0 = 2 * Double.pi * frequency / sampleRate
        let alpha = sin(w0) / (2 * q)
        let a0 = 1 + alpha
        var f = Biquad()
        f.b0 = alpha / a0
        f.b1 = 0
        f.b2 = -alpha / a0
        f.a1 = -2 * cos(w0) / a0
        f.a2 = (1 - alpha) / a0
        f.kind = 1
        f.frequency = frequency
        f.q = q
        return f
    }

    private static func notch(frequency: Double, q: Double, sampleRate: Double) -> Biquad {
        let w0 = 2 * Double.pi * frequency / sampleRate
        let alpha = sin(w0) / (2 * q)
        let a0 = 1 + alpha
        var f = Biquad()
        f.b0 = 1 / a0
        f.b1 = -2 * cos(w0) / a0
        f.b2 = 1 / a0
        f.a1 = f.b1
        f.a2 = (1 - alpha) / a0
        f.kind = 2
        f.frequency = frequency
        f.q = q
        return f
    }

    public mutating func processInterleaved(_ buffer: UnsafeMutableBufferPointer<Float>, frameCount: Int, channelCount: Int) {
        guard isActive, channelCount > 0, buffer.count >= frameCount * channelCount else { return }
        let channels = min(channelCount, 2)
        var resetAll = false
        for frame in 0..<frameCount {
            for channel in 0..<channels {
                let index = frame * channelCount + channel
                var x = Double(buffer[index])
                for stage in 0..<muteStages.count { x = muteStages[stage].process(x, channel: channel) }
                if !soloStages.isEmpty {
                    for stage in 0..<soloStages.count { x = soloStages[stage].process(x, channel: channel) }
                    // A single frequency slice is much quieter than the full music, so it is lifted and then
                    // softly limited to keep it safe for the speakers.
                    x = Self.softClip(x * soloGain)
                }
                if !x.isFinite { x = 0; resetAll = true }
                buffer[index] = Float(x)
            }
        }
        if resetAll { rebuild(resetStates: true) }
    }
}
