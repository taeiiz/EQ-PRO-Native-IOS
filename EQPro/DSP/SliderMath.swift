import Foundation

/// Mapping between slider position (0...1) and value. Frequencies use a logarithmic scale so every
/// part of the slider changes the pitch by the same musical amount.
public enum SliderMath {
    public static func fraction(of value: Double, lower: Double, upper: Double, logarithmic: Bool) -> Double {
        let c = min(max(value, lower), upper)
        if logarithmic && lower > 0 { return log(c / lower) / log(upper / lower) }
        return upper > lower ? (c - lower) / (upper - lower) : 0
    }

    public static func value(for fraction: Double, lower: Double, upper: Double, logarithmic: Bool) -> Double {
        let f = min(1, max(0, fraction))
        let raw = (logarithmic && lower > 0) ? lower * pow(upper / lower, f) : lower + (upper - lower) * f
        return min(upper, max(lower, rounded(raw, logarithmic: logarithmic, span: upper - lower)))
    }

    /// Three significant digits for frequencies; 0.1 or 0.01 steps for everything else.
    public static func rounded(_ v: Double, logarithmic: Bool, span: Double) -> Double {
        if logarithmic {
            guard v != 0 else { return 0 }
            let magnitude = pow(10, floor(log10(abs(v))) - 2)
            return (v / magnitude).rounded() * magnitude
        }
        let step = span <= 10 ? 0.01 : 0.1
        return (v / step).rounded() * step
    }
}
