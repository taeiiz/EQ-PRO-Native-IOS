import Foundation
enum PresetSharing {
    static func sanitized(_ preset: EQPreset) -> EQPreset? {
        func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double { min(max(value, low), high) }
        let name = String(preset.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        guard !name.isEmpty,
              preset.gains.count == 31 || preset.gains.count == 10,
              preset.gains.allSatisfy({ $0.isFinite }),
              preset.masterGain.isFinite else { return nil }
        var cleanScene: EQScene?
        if let s = preset.scene {
            guard s.gains.count == 31, s.paramFrequency.count == 4, s.paramGain.count == 4,
                  s.paramQ.count == 4, s.rightGains == nil || s.rightGains?.count == 31 else { return nil }
            let rightParam = [s.paramRightFrequency, s.paramRightGain, s.paramRightQ]
            let rightParamCount = rightParam.compactMap { $0 }.count
            guard rightParamCount == 0 || (rightParamCount == 3 && rightParam.allSatisfy { $0?.count == 4 }) else { return nil }
            var numbers: [Double] = []
            numbers.append(contentsOf: s.gains)
            numbers.append(contentsOf: s.paramFrequency)
            numbers.append(contentsOf: s.paramGain)
            numbers.append(contentsOf: s.paramQ)
            numbers.append(contentsOf: s.rightGains ?? [])
            numbers.append(contentsOf: s.paramRightFrequency ?? [])
            numbers.append(contentsOf: s.paramRightGain ?? [])
            numbers.append(contentsOf: s.paramRightQ ?? [])
            numbers.append(contentsOf: [s.masterGain, s.trimGain, s.hpf, s.lpf])
            numbers.append(contentsOf: [s.dynamicsThreshold, s.dynamicsHeadroom])
            guard numbers.allSatisfy({ $0.isFinite }) else { return nil }
            cleanScene = EQScene(
                gains: s.gains.map { clamp($0, -12, 12) },
                masterGain: clamp(s.masterGain, -24, 24),
                trimGain: clamp(s.trimGain, -12, 12),
                eqEnabled: s.eqEnabled,
                paramEnabled: s.paramEnabled,
                paramFrequency: s.paramFrequency.map { clamp($0, 20, 20000) },
                paramGain: s.paramGain.map { clamp($0, -12, 12) },
                paramQ: s.paramQ.map { clamp($0, 0.1, 5) },
                crossoverEnabled: s.crossoverEnabled,
                hpf: clamp(s.hpf, 20, 2000),
                lpf: clamp(s.lpf, 1000, 20000),
                dynamicsEnabled: s.dynamicsEnabled,
                dynamicsThreshold: clamp(s.dynamicsThreshold, -60, 0),
                dynamicsHeadroom: clamp(s.dynamicsHeadroom, 0, 10),
                rightGains: s.rightGains?.map { clamp($0, -12, 12) },
                eqLinked: s.eqLinked,
                paramRightFrequency: s.paramRightFrequency?.map { clamp($0, 20, 20000) },
                paramRightGain: s.paramRightGain?.map { clamp($0, -12, 12) },
                paramRightQ: s.paramRightQ?.map { clamp($0, 0.1, 5) },
                paramLinked: s.paramLinked)
        }
        return EQPreset(name: name,
                        gains: preset.gains.map { clamp($0, -12, 12) },
                        masterGain: clamp(preset.masterGain, -24, 24),
                        scene: cleanScene)
    }

}
