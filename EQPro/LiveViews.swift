import SwiftUI

// Small views that observe the fast MeterHub. Because only these redraw on every meter tick,
// dragging faders and scrolling stay smooth while the rest of the screen is left alone.

enum SpectrumSource {
    case output, left, right, pre, average, peakHold
}

enum MeterKind {
    case rms, peak, correlation, micRMS
}

/// Marks a frequency on a LED spectrum (selected EQ band, crossover point, test tone ...).
struct LEDMarker: Identifiable {
    let id = UUID()
    var frequency: Double
    var color: Color
}

/// Maps a frequency to 0...1 across the analyzer, which is log spaced from 25 Hz to ~22.8 kHz.
func spectrumPosition(_ frequency: Double) -> CGFloat {
    let low: Double = 25.0
    let high: Double = 22_800.0
    let value: Double = log(max(frequency, low) / low) / log(high / low)
    return CGFloat(max(0.0, min(1.0, value)))
}

/// Segmented LED style spectrum drawn with Canvas (cheap to redraw many times per second).
struct LEDSpectrum: View {
    @EnvironmentObject private var meters: MeterHub
    var source: SpectrumSource = .output
    var markers: [LEDMarker] = []
    var height: CGFloat = 96
    var columns: Int = 32
    var segments: Int = 14

    private func values() -> [Double] {
        switch source {
        case .output: return meters.spectrum
        case .left: return meters.leftSpectrum
        case .right: return meters.rightSpectrum
        case .pre: return meters.preSpectrum
        case .average: return meters.averageSpectrum
        case .peakHold: return meters.peakHoldSpectrum
        }
    }

    private func level(_ data: [Double], column: Int) -> CGFloat {
        guard !data.isEmpty else { return 0 }
        let first: Int = column * data.count / columns
        let last: Int = max(first, min(data.count - 1, (column + 1) * data.count / columns - 1))
        var peak: Double = -90
        for index in first...last { peak = max(peak, data[index]) }
        let normalized: Double = (peak + 80.0) / 80.0
        return CGFloat(max(0.0, min(1.0, normalized)))
    }

    private func ledColor(_ row: Int) -> Color {
        let fraction: Double = Double(row) / Double(max(1, segments - 1))
        if fraction > 0.85 { return Color.red }
        if fraction > 0.65 { return Color.yellow }
        return Color.green
    }

    var body: some View {
        let data: [Double] = values()
        Canvas { context, size in
            let gap: CGFloat = 1.5
            let columnWidth: CGFloat = (size.width - gap * CGFloat(columns - 1)) / CGFloat(columns)
            let rowHeight: CGFloat = (size.height - gap * CGFloat(segments - 1)) / CGFloat(segments)
            for column in 0..<columns {
                let lit: Int = Int((level(data, column: column) * CGFloat(segments)).rounded())
                let x: CGFloat = CGFloat(column) * (columnWidth + gap)
                for row in 0..<segments {
                    let y: CGFloat = size.height - CGFloat(row + 1) * rowHeight - CGFloat(row) * gap
                    let rect = CGRect(x: x, y: y, width: columnWidth, height: rowHeight)
                    let color: Color = ledColor(row)
                    let fill: Color = row < lit ? color : color.opacity(0.10)
                    context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(fill))
                }
            }
            for marker in markers {
                let x: CGFloat = spectrumPosition(marker.frequency) * size.width
                var line = Path()
                line.move(to: CGPoint(x: x, y: 0))
                line.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(line, with: .color(marker.color), lineWidth: 1.5)
            }
        }
        .frame(height: height)
        .background(Color.black.opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

struct LiveLevelStrip: View {
    @EnvironmentObject private var meters: MeterHub
    var body: some View { LevelStrip(peakDB: meters.outputPeak) }
}

/// dBFS readout or correlation readout that updates by itself.
struct LiveMeter: View {
    @EnvironmentObject private var meters: MeterHub
    var title: String
    var kind: MeterKind

    private var text: String {
        switch kind {
        case .rms: return String(format: "%.1f dBFS", meters.outputRMS)
        case .peak: return String(format: "%.1f dBFS", meters.outputPeak)
        case .micRMS: return String(format: "%.1f dBFS", meters.micRMS)
        case .correlation: return String(format: "%.2f", meters.stereoCorrelation)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.secondary)
            Text(text).font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(Color.green)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MicSpectrumView: View {
    @EnvironmentObject private var meters: MeterHub
    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(meters.micSpectrum.indices, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2).fill(Color.green.opacity(0.85))
                    .frame(maxWidth: .infinity)
                    .frame(height: CGFloat(max(2.0, min(80.0, (meters.micSpectrum[i] + 90.0) * 0.9))))
            }
        }
        .frame(height: 84, alignment: .bottom)
    }
}

/// Elapsed time, seek slider and total time.
struct LivePlaybackBar: View {
    @EnvironmentObject private var audio: AudioEngineManager
    @EnvironmentObject private var meters: MeterHub

    var body: some View {
        HStack {
            Text(audio.formattedTime(meters.currentTime))
            Slider(value: Binding(get: { meters.currentTime }, set: { audio.seek(to: $0) }),
                   in: 0...max(audio.duration, 1))
                .tint(.green)
            Text(audio.formattedTime(audio.duration))
        }
        .font(.system(size: 11, design: .monospaced))
    }
}
