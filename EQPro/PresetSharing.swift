import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import UIKit

/// Share codes ("EQPRO1:" + base64 of zlib-compressed JSON) and QR images for presets,
/// plus validation of anything that comes from outside the app.
enum PresetSharing {
    static let prefix = "EQPRO1:"

    static func code(for preset: EQPreset) -> String? {
        guard let json = try? JSONEncoder().encode(preset) else { return nil }
        let packed = (try? (json as NSData).compressed(using: .zlib) as Data) ?? json
        return prefix + packed.base64EncodedString()
    }

    static func preset(fromCode text: String) -> EQPreset? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(prefix),
              let raw = Data(base64Encoded: String(trimmed.dropFirst(prefix.count)),
                             options: .ignoreUnknownCharacters) else { return nil }
        let json = (try? (raw as NSData).decompressed(using: .zlib) as Data) ?? raw
        guard let decoded = try? JSONDecoder().decode(EQPreset.self, from: json) else { return nil }
        return sanitized(decoded)
    }

    /// QR image for the text, or nil when it is too large for a QR code.
    static func qrImage(for text: String, scale: CGFloat = 8) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "L"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)),
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }

    /// Rejects presets with wrong array sizes or non-finite numbers and clamps every value to the
    /// range the UI allows. Imported data must never be able to index out of bounds later.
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
