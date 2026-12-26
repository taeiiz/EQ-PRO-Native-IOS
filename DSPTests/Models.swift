import Foundation
struct EQPreset: Codable, Identifiable {
    var id: String { name }
    let name: String
    let gains: [Double]
    let masterGain: Double
    let scene: EQScene?

    init(name: String, gains: [Double], masterGain: Double, scene: EQScene? = nil) {
        self.name = name
        self.gains = gains
        self.masterGain = masterGain
        self.scene = scene
    }
}
struct EQScene: Codable {
    let gains: [Double]
    let masterGain: Double
    let trimGain: Double
    let eqEnabled: Bool
    let paramEnabled: Bool
    let paramFrequency: [Double]
    let paramGain: [Double]
    let paramQ: [Double]
    let crossoverEnabled: Bool
    let hpf: Double
    let lpf: Double
    let dynamicsEnabled: Bool
    let dynamicsThreshold: Double
    let dynamicsHeadroom: Double
    // Added with the independent L/R EQ; optional so older saved scenes and presets still decode.
    var rightGains: [Double]? = nil
    var eqLinked: Bool? = nil
    var paramRightFrequency: [Double]? = nil
    var paramRightGain: [Double]? = nil
    var paramRightQ: [Double]? = nil
    var paramLinked: Bool? = nil
}
