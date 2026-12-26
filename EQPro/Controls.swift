import SwiftUI
import UIKit

/// Slider with a big white knob.
/// - Double-tap the knob to put the value back to its default.
/// - `logarithmic` spreads frequencies evenly per octave (low frequencies are no longer too fast).
/// - Drag away from the track while sliding to slow down: far = half, farther = quarter, very far = fine.
struct ResetSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let defaultValue: Double
    var logarithmic = false
    var onBegan: (() -> Void)? = nil
    var onEnded: (() -> Void)? = nil
    var onReset: (() -> Void)? = nil

    @State private var dragFraction: Double?
    @State private var lastX: CGFloat = 0

    private let thumb: CGFloat = 26

    private func fraction(of v: Double) -> Double {
        SliderMath.fraction(of: v, lower: range.lowerBound, upper: range.upperBound, logarithmic: logarithmic)
    }

    private func valueFor(_ f: Double) -> Double {
        SliderMath.value(for: f, lower: range.lowerBound, upper: range.upperBound, logarithmic: logarithmic)
    }

    private func scrubSpeed(_ vertical: CGFloat) -> Double {
        let d: CGFloat = abs(vertical)
        if d > 200 { return 0.1 }
        if d > 120 { return 0.25 }
        if d > 60 { return 0.5 }
        return 1
    }

    var body: some View {
        GeometryReader { geo in
            let usable: CGFloat = max(1, geo.size.width - thumb)
            let f: CGFloat = CGFloat(fraction(of: value))
            ZStack(alignment: .leading) {
                Capsule().fill(Color(white: 0.16)).frame(height: 6)
                Capsule().fill(Theme.accent).frame(width: usable * f + thumb / 2, height: 6)
                Circle()
                    .fill(Color.white)
                    .frame(width: thumb, height: thumb)
                    .shadow(color: Color.black.opacity(0.5), radius: 2, y: 1)
                    .offset(x: usable * f)
                    .highPriorityGesture(TapGesture(count: 2).onEnded {
                        Haptics.tap()
                        if let onReset { onReset() } else { value = defaultValue }
                    })
            }
            .frame(height: 30)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        if dragFraction == nil {
                            dragFraction = fraction(of: value)
                            lastX = g.translation.width
                            onBegan?()
                        }
                        let dx: CGFloat = g.translation.width - lastX
                        lastX = g.translation.width
                        let moved: Double = Double(dx / usable) * scrubSpeed(g.translation.height)
                        let next: Double = min(1, max(0, (dragFraction ?? 0) + moved))
                        dragFraction = next
                        value = valueFor(next)
                    }
                    .onEnded { _ in
                        dragFraction = nil
                        onEnded?()
                    }
            )
        }
        .frame(height: 30)
    }
}

enum Haptics {
    /// Short tap used when a value is reset. Can be turned off in Settings.
    static func tap() {
        let enabled: Bool = UserDefaults.standard.object(forKey: "eqpro.haptics") as? Bool ?? true
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
}
