import Foundation

/// Helpers for reading the 64-band log spectrum shown in the app: which frequency each bin is,
/// where the loudest band is, and where the output differs from the input.
public enum SpectrumAnalysis {
    public static let lowFrequency: Double = 25

    /// Top of the analyzer: 95 % of Nyquist (about 22.8 kHz at 48 kHz).
    public static func highFrequency(sampleRate: Double) -> Double {
        max(1000, sampleRate * 0.5) * 0.95
    }

    public static func frequency(ofBin index: Int, count: Int, high: Double) -> Double {
        guard count > 1 else { return lowFrequency }
        let t = Double(max(0, min(count - 1, index))) / Double(count - 1)
        return lowFrequency * pow(high / lowFrequency, t)
    }

    /// 0...1 position of a frequency across the analyzer width.
    public static func position(of frequency: Double, high: Double) -> Double {
        let clamped = max(lowFrequency, min(high, frequency))
        return log(clamped / lowFrequency) / log(high / lowFrequency)
    }

    public static func bin(forFrequency frequency: Double, count: Int, high: Double) -> Int {
        let p = position(of: frequency, high: high)
        return max(0, min(count - 1, Int((p * Double(count - 1)).rounded())))
    }

    public struct Zone: Equatable, Sendable {
        public let english: String
        public let thai: String
    }

    public static func zone(for frequency: Double) -> Zone {
        switch frequency {
        case ..<60: return Zone(english: "SUB-BASS", thai: "ซับเบส")
        case ..<250: return Zone(english: "BASS", thai: "เบส")
        case ..<500: return Zone(english: "LOW-MID", thai: "กลางต่ำ")
        case ..<2000: return Zone(english: "MID", thai: "กลาง")
        case ..<4000: return Zone(english: "UPPER-MID", thai: "กลางสูง")
        case ..<6000: return Zone(english: "PRESENCE", thai: "ความชัด")
        default: return Zone(english: "AIR", thai: "แหลม/ประกาย")
        }
    }

    /// Index of the table entry closest to `frequency` on a log scale.
    public static func nearestBand(to frequency: Double, in table: [Float]) -> Int {
        guard !table.isEmpty else { return 0 }
        var best = 0
        var bestDistance = Double.infinity
        for (index, value) in table.enumerated() {
            let distance = abs(log(max(frequency, 1) / Double(max(value, 1))))
            if distance < bestDistance { bestDistance = distance; best = index }
        }
        return best
    }

    public struct Peak: Equatable, Sendable {
        public let frequency: Double
        public let level: Double
        public let zone: Zone
    }

    /// Loudest bin, or nil when everything is below `floor` (silence).
    public static func peak(of values: [Double], high: Double, floor: Double = -75) -> Peak? {
        guard !values.isEmpty else { return nil }
        var bestIndex = 0
        var bestValue = -Double.infinity
        for (index, value) in values.enumerated() where value > bestValue {
            bestValue = value
            bestIndex = index
        }
        guard bestValue > floor else { return nil }
        let frequency = Self.frequency(ofBin: bestIndex, count: values.count, high: high)
        return Peak(frequency: frequency, level: bestValue, zone: zone(for: frequency))
    }

    public struct ZoneLevel: Equatable, Sendable {
        public let zone: Zone
        public let level: Double
        public let frequency: Double
    }

    /// Loudest bin inside each of the seven zones (sub-bass ... air).
    public static func zoneLevels(of values: [Double], high: Double) -> [ZoneLevel] {
        let edges: [Double] = [lowFrequency, 60, 250, 500, 2000, 4000, 6000, high * 1.0001]
        var result: [ZoneLevel] = []
        for z in 0..<(edges.count - 1) {
            var best = -90.0
            var bestFrequency = (edges[z] * edges[z + 1]).squareRoot()
            for (index, value) in values.enumerated() {
                let f = frequency(ofBin: index, count: values.count, high: high)
                if f >= edges[z] && f < edges[z + 1] && value > best { best = value; bestFrequency = f }
            }
            result.append(ZoneLevel(zone: zone(for: (edges[z] * edges[z + 1]).squareRoot()), level: best, frequency: bestFrequency))
        }
        return result
    }

    public struct Difference: Equatable, Sendable {
        public let startFrequency: Double
        public let endFrequency: Double
        public let peakFrequency: Double
        /// Signed dB at the point of largest difference (positive = post is louder than pre).
        public let peakDifference: Double
        public let zone: Zone
    }

    /// Regions where `post` differs from `pre` by at least `threshold` dB over two or more bins.
    /// Sorted by size of the difference, largest first.
    public static func differences(pre: [Double], post: [Double], high: Double,
                                   threshold: Double = 3, floor: Double = -75) -> [Difference] {
        let count = min(pre.count, post.count)
        guard count > 1 else { return [] }
        var diffs = [Double](repeating: 0, count: count)
        for i in 0..<count where pre[i] > floor || post[i] > floor {
            diffs[i] = max(-40, min(40, post[i] - pre[i]))
        }
        var result: [Difference] = []
        var start: Int?
        var sign = 0.0
        func close(_ end: Int) {
            guard let s = start, end - s + 1 >= 2 else { start = nil; return }
            var peakIndex = s
            for i in s...end where abs(diffs[i]) > abs(diffs[peakIndex]) { peakIndex = i }
            let peakFrequency = frequency(ofBin: peakIndex, count: count, high: high)
            result.append(Difference(startFrequency: frequency(ofBin: s, count: count, high: high),
                                     endFrequency: frequency(ofBin: end, count: count, high: high),
                                     peakFrequency: peakFrequency,
                                     peakDifference: diffs[peakIndex],
                                     zone: zone(for: peakFrequency)))
            start = nil
        }
        for i in 0..<count {
            let d = diffs[i]
            if abs(d) >= threshold {
                if start == nil { start = i; sign = d >= 0 ? 1 : -1 }
                else if (d >= 0 ? 1.0 : -1.0) != sign { close(i - 1); start = i; sign = d >= 0 ? 1 : -1 }
            } else if start != nil {
                close(i - 1)
            }
        }
        if start != nil { close(count - 1) }
        return result.sorted { abs($0.peakDifference) > abs($1.peakDifference) }
    }

    /// Fast attack, slow release (in dB per update) so the display stays calm without lagging behind peaks.
    public static func smoothed(previous: [Double], new: [Double], fall: Double) -> [Double] {
        guard previous.count == new.count else { return new }
        var out = new
        for i in 0..<new.count { out[i] = max(new[i], previous[i] - fall) }
        return out
    }

    /// LED fill 0...1 for a level in dB.
    public static func ledLevel(_ db: Double, floor: Double = -75, ceiling: Double = -5) -> Double {
        max(0, min(1, (db - floor) / (ceiling - floor)))
    }
}
