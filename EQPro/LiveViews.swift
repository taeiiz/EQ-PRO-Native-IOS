import SwiftUI

// Small views that observe the fast MeterHub. Because only these redraw on every meter tick,
// dragging faders and scrolling stay smooth while the rest of the screen is left alone.

enum SpectrumSource {
    case output, left, right, pre, average, peakHold

    /// Index used by `MeterDemand` (6 is reserved for the pre/post difference view).
    var demandIndex: Int {
        switch self {
        case .output: return 0
        case .left: return 1
        case .right: return 2
        case .pre: return 3
        case .average: return 4
        case .peakHold: return 5
        }
    }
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

enum SpectrumStyle: Int, CaseIterable, Identifiable {
    case led, bars, line, area, mirror, dots
    var id: Int { rawValue }

    var english: String {
        switch self {
        case .led: return "LED"
        case .bars: return "BARS"
        case .line: return "LINE"
        case .area: return "AREA"
        case .mirror: return "MIRROR"
        case .dots: return "DOTS"
        }
    }

    var thai: String {
        switch self {
        case .led: return "ไฟ LED"
        case .bars: return "แท่งทึบ"
        case .line: return "เส้น"
        case .area: return "พื้นที่"
        case .mirror: return "สะท้อน"
        case .dots: return "จุด"
        }
    }

    var symbol: String {
        switch self {
        case .led: return "square.grid.3x3.fill"
        case .bars: return "chart.bar.fill"
        case .line: return "waveform.path.ecg"
        case .area: return "mountain.2.fill"
        case .mirror: return "arrow.up.and.down"
        case .dots: return "circle.dotted"
        }
    }
}

/// Spectrum drawn with Canvas (cheap to redraw many times per second) in six styles; the button in the
/// corner cycles through them and the choice is remembered. Optional frequency axis and numeric read-out.
struct LEDSpectrum: View {
    @EnvironmentObject private var meters: MeterHub
    @AppStorage("eqpro.spectrumStyle") private var styleRaw: Int = 0
    @AppStorage("eqpro.ledColumns") private var prefColumns: Int = 32
    @AppStorage("eqpro.ledSegments") private var prefSegments: Int = 14
    var source: SpectrumSource = .output
    var markers: [LEDMarker] = []
    var height: CGFloat = 96
    var showAxis: Bool = true
    var showReadout: Bool = false

    private var style: SpectrumStyle { SpectrumStyle(rawValue: styleRaw) ?? .led }
    private var columns: Int { max(8, min(64, prefColumns)) }
    private var segments: Int { max(6, min(30, prefSegments)) }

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
        return CGFloat(SpectrumAnalysis.ledLevel(peak))
    }

    private func ledColor(_ row: Int) -> Color {
        let fraction: Double = Double(row) / Double(max(1, segments - 1))
        if fraction > 0.85 { return Color.red }
        if fraction > 0.65 { return Color.yellow }
        return Color.green
    }

    private func levelColor(_ level: CGFloat) -> Color {
        if level > 0.85 { return Color.red }
        if level > 0.65 { return Color.yellow }
        return Theme.accent
    }

    private func drawLED(_ context: inout GraphicsContext, _ size: CGSize, _ data: [Double]) {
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
    }

    private func drawBars(_ context: inout GraphicsContext, _ size: CGSize, _ data: [Double]) {
        let gap: CGFloat = 2
        let columnWidth: CGFloat = (size.width - gap * CGFloat(columns - 1)) / CGFloat(columns)
        for column in 0..<columns {
            let l: CGFloat = level(data, column: column)
            let barHeight: CGFloat = max(2, l * size.height)
            let x: CGFloat = CGFloat(column) * (columnWidth + gap)
            let rect = CGRect(x: x, y: size.height - barHeight, width: columnWidth, height: barHeight)
            context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(levelColor(l).opacity(0.92)))
        }
    }

    private func curvePath(_ size: CGSize, _ data: [Double]) -> Path {
        var path = Path()
        guard data.count > 1 else { return path }
        for (i, value) in data.enumerated() {
            let x: CGFloat = CGFloat(i) / CGFloat(data.count - 1) * size.width
            let y: CGFloat = size.height * (1 - CGFloat(SpectrumAnalysis.ledLevel(value)))
            if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        return path
    }

    private func drawLine(_ context: inout GraphicsContext, _ size: CGSize, _ data: [Double]) {
        context.stroke(curvePath(size, data), with: .color(Theme.accent), lineWidth: 2.2)
    }

    private func drawArea(_ context: inout GraphicsContext, _ size: CGSize, _ data: [Double]) {
        var area: Path = curvePath(size, data)
        area.addLine(to: CGPoint(x: size.width, y: size.height))
        area.addLine(to: CGPoint(x: 0, y: size.height))
        area.closeSubpath()
        context.fill(area, with: .color(Theme.accent.opacity(0.32)))
        context.stroke(curvePath(size, data), with: .color(Theme.accent), lineWidth: 2)
    }

    private func drawMirror(_ context: inout GraphicsContext, _ size: CGSize, _ data: [Double]) {
        let gap: CGFloat = 2
        let columnWidth: CGFloat = (size.width - gap * CGFloat(columns - 1)) / CGFloat(columns)
        let mid: CGFloat = size.height / 2
        for column in 0..<columns {
            let l: CGFloat = level(data, column: column)
            let half: CGFloat = max(1, l * mid)
            let x: CGFloat = CGFloat(column) * (columnWidth + gap)
            let rect = CGRect(x: x, y: mid - half, width: columnWidth, height: half * 2)
            context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(levelColor(l).opacity(0.9)))
        }
    }

    private func drawDots(_ context: inout GraphicsContext, _ size: CGSize, _ data: [Double]) {
        let gap: CGFloat = 2
        let columnWidth: CGFloat = (size.width - gap * CGFloat(columns - 1)) / CGFloat(columns)
        let dot: CGFloat = max(4, min(10, columnWidth))
        for column in 0..<columns {
            let l: CGFloat = level(data, column: column)
            let x: CGFloat = CGFloat(column) * (columnWidth + gap) + (columnWidth - dot) / 2
            let y: CGFloat = (size.height - dot) * (1 - l)
            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: dot, height: dot)), with: .color(levelColor(l)))
        }
    }

    private static let axisTicks: [(Double, String)] = [
        (31.5, "31"), (63, "63"), (125, "125"), (250, "250"), (500, "500"),
        (1000, "1k"), (2000, "2k"), (4000, "4k"), (8000, "8k"), (16000, "16k")
    ]

    private var styleButton: some View {
        Button { styleRaw = (styleRaw + 1) % SpectrumStyle.allCases.count } label: {
            HStack(spacing: 3) {
                Image(systemName: style.symbol)
                Text(style.english + " " + style.thai)
            }
            .font(.system(size: 8, weight: .bold, design: .monospaced))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color.black.opacity(0.6))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(4)
    }

    var body: some View {
        let data: [Double] = values()
        let high: Double = meters.highFrequency
        VStack(alignment: .leading, spacing: 4) {
            Canvas { context, size in
                switch style {
                case .led: drawLED(&context, size, data)
                case .bars: drawBars(&context, size, data)
                case .line: drawLine(&context, size, data)
                case .area: drawArea(&context, size, data)
                case .mirror: drawMirror(&context, size, data)
                case .dots: drawDots(&context, size, data)
                }
                for marker in markers {
                    let x: CGFloat = CGFloat(SpectrumAnalysis.position(of: marker.frequency, high: high)) * size.width
                    var line = Path()
                    line.move(to: CGPoint(x: x, y: 0))
                    line.addLine(to: CGPoint(x: x, y: size.height))
                    context.stroke(line, with: .color(marker.color), lineWidth: 1.5)
                }
            }
            .frame(height: height)
            .background(Color.black.opacity(0.35))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .topTrailing) { styleButton }
            if showAxis {
                Canvas { context, size in
                    for tick in Self.axisTicks {
                        let x: CGFloat = CGFloat(SpectrumAnalysis.position(of: tick.0, high: high)) * size.width
                        context.draw(Text(tick.1).font(.system(size: 8, design: .monospaced)).foregroundColor(Color.gray),
                                     at: CGPoint(x: x, y: size.height / 2))
                    }
                }
                .frame(height: 11)
            }
            if showReadout {
                SpectrumReadout(values: data, high: high)
            }
        }
        .onAppear { meters.demand.add(source.demandIndex) }
        .onDisappear { meters.demand.remove(source.demandIndex) }
    }
}

/// Numbers for the spectrum: loudest frequency, its level, which zone it is in, and the level of every zone.
struct SpectrumReadout: View {
    let values: [Double]
    let high: Double

    var body: some View {
        let peak: SpectrumAnalysis.Peak? = SpectrumAnalysis.peak(of: values, high: high)
        let zones: [SpectrumAnalysis.ZoneLevel] = SpectrumAnalysis.zoneLevels(of: values, high: high)
        VStack(alignment: .leading, spacing: 5) {
            if let peak {
                let band: Int = SpectrumAnalysis.nearestBand(to: peak.frequency, in: StereoEQDSP.standard31Frequencies)
                let bandText: String = frequencyText(StereoEQDSP.standard31Frequencies[band])
                Text("PEAK (จุดสูงสุด) \(frequencyText(Float(peak.frequency))) • \(String(format: "%.1f", peak.level)) dB • \(peak.zone.english) (\(peak.zone.thai)) • ใกล้แบนด์ EQ \(band + 1) = \(bandText)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.accent)
            } else {
                Text("PEAK (จุดสูงสุด) -- ไม่มีสัญญาณ (เล่นเพลงเพื่อดู)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.gray)
            }
            HStack(spacing: 4) {
                ForEach(zones.indices, id: \.self) { i in
                    let z: SpectrumAnalysis.ZoneLevel = zones[i]
                    let isLoudest: Bool = peak?.zone == z.zone
                    VStack(spacing: 1) {
                        Text(z.level <= -89 ? "--" : String(format: "%.0f", z.level))
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(isLoudest ? Theme.accent : Color.white)
                        Text(z.zone.english)
                            .font(.system(size: 7, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color.gray)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(z.zone.thai)
                            .font(.system(size: 7))
                            .foregroundStyle(Color.gray)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .background(isLoudest ? Theme.accent.opacity(0.18) : Color(white: 0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }
        }
    }
}

/// Live LED column for one EQ band: shows the level of the music around that band's frequency.
struct BandLED: View {
    @EnvironmentObject private var meters: MeterHub
    let frequency: Float
    var segments: Int = 16

    var body: some View {
        let data: [Double] = meters.spectrum
        let high: Double = meters.highFrequency
        Canvas { context, size in
            guard !data.isEmpty else { return }
            let center: Int = SpectrumAnalysis.bin(forFrequency: Double(frequency), count: data.count, high: high)
            var peak: Double = -90
            for i in max(0, center - 1)...min(data.count - 1, center + 1) { peak = max(peak, data[i]) }
            let lit: Int = Int((SpectrumAnalysis.ledLevel(peak) * Double(segments)).rounded())
            let gap: CGFloat = 1.2
            let rowHeight: CGFloat = (size.height - gap * CGFloat(segments - 1)) / CGFloat(segments)
            for row in 0..<segments {
                let y: CGFloat = size.height - CGFloat(row + 1) * rowHeight - CGFloat(row) * gap
                let fraction: Double = Double(row) / Double(max(1, segments - 1))
                let color: Color = fraction > 0.85 ? Color.red : (fraction > 0.65 ? Color.yellow : Color.green)
                let rect = CGRect(x: 0, y: y, width: size.width, height: rowHeight)
                context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(row < lit ? color : color.opacity(0.10)))
            }
        }
        .frame(width: 7)
        .onAppear { meters.demand.add(0) }
        .onDisappear { meters.demand.remove(0) }
    }
}

/// RTA view with the signal before the EQ (white line) and after it (colored line). Regions where the
/// output differs from the input by 3 dB or more are shaded: green = boosted, red = reduced.
struct RTADiffView: View {
    @EnvironmentObject private var meters: MeterHub
    @EnvironmentObject private var audio: AudioEngineManager
    var height: CGFloat = 200

    private static let ticks: [(Double, String)] = [
        (31.5, "31"), (63, "63"), (125, "125"), (250, "250"), (500, "500"),
        (1000, "1k"), (2000, "2k"), (4000, "4k"), (8000, "8k"), (16000, "16k")
    ]

    var body: some View {
        let high: Double = meters.highFrequency
        let pre: [Double] = meters.preSpectrum
        let post: [Double] = meters.spectrum
        let regions: [SpectrumAnalysis.Difference] = SpectrumAnalysis.differences(pre: pre, post: post, high: high)
        let hasPre: Bool = pre.contains { $0 > -80 }
        VStack(alignment: .leading, spacing: 8) {
            Canvas { context, size in
                let top: CGFloat = 8
                let bottom: CGFloat = size.height - 16
                let plotHeight: CGFloat = bottom - top
                func xFor(_ index: Int, _ count: Int) -> CGFloat { CGFloat(index) / CGFloat(max(1, count - 1)) * size.width }
                func yFor(_ db: Double) -> CGFloat {
                    let f: Double = SpectrumAnalysis.ledLevel(db, floor: -80, ceiling: -10)
                    return bottom - CGFloat(f) * plotHeight
                }
                var grid = Path()
                for db in [-20.0, -40.0, -60.0] {
                    grid.move(to: CGPoint(x: 0, y: yFor(db)))
                    grid.addLine(to: CGPoint(x: size.width, y: yFor(db)))
                }
                for tick in Self.ticks {
                    let x: CGFloat = CGFloat(SpectrumAnalysis.position(of: tick.0, high: high)) * size.width
                    grid.move(to: CGPoint(x: x, y: top))
                    grid.addLine(to: CGPoint(x: x, y: bottom))
                    context.draw(Text(tick.1).font(.system(size: 8, design: .monospaced)).foregroundColor(Color.gray),
                                 at: CGPoint(x: x, y: size.height - 7))
                }
                context.stroke(grid, with: .color(Color.gray.opacity(0.22)), lineWidth: 1)
                for db in [-20.0, -40.0, -60.0] {
                    context.draw(Text("\(Int(db))").font(.system(size: 8, design: .monospaced)).foregroundColor(Color.gray),
                                 at: CGPoint(x: 10, y: yFor(db) - 6))
                }
                guard post.count > 1 else { return }
                for region in regions {
                    let a: Int = SpectrumAnalysis.bin(forFrequency: region.startFrequency, count: post.count, high: high)
                    let b: Int = SpectrumAnalysis.bin(forFrequency: region.endFrequency, count: post.count, high: high)
                    guard b > a, pre.count == post.count else { continue }
                    var area = Path()
                    area.move(to: CGPoint(x: xFor(a, post.count), y: yFor(pre[a])))
                    for i in a...b { area.addLine(to: CGPoint(x: xFor(i, post.count), y: yFor(pre[i]))) }
                    for i in stride(from: b, through: a, by: -1) { area.addLine(to: CGPoint(x: xFor(i, post.count), y: yFor(post[i]))) }
                    area.closeSubpath()
                    let fill: Color = region.peakDifference >= 0 ? Color.green : Color.red
                    context.fill(area, with: .color(fill.opacity(0.45)))
                }
                if hasPre && pre.count == post.count {
                    var prePath = Path()
                    for i in 0..<pre.count {
                        let p = CGPoint(x: xFor(i, pre.count), y: yFor(pre[i]))
                        if i == 0 { prePath.move(to: p) } else { prePath.addLine(to: p) }
                    }
                    context.stroke(prePath, with: .color(Color.white.opacity(0.85)), lineWidth: 1.4)
                }
                var postPath = Path()
                for i in 0..<post.count {
                    let p = CGPoint(x: xFor(i, post.count), y: yFor(post[i]))
                    if i == 0 { postPath.move(to: p) } else { postPath.addLine(to: p) }
                }
                context.stroke(postPath, with: .color(Theme.accent), lineWidth: 2.4)
            }
            .frame(height: height)
            .background(Color.black.opacity(0.35))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            HStack(spacing: 14) {
                legend(Color.white, "ก่อนปรับ EQ (PRE)")
                legend(Theme.accent, "หลังปรับ (POST)")
                legend(Color.green.opacity(0.7), "เพิ่ม")
                legend(Color.red.opacity(0.7), "ลด")
            }
            if !audio.dspAvailable {
                Text("โหมดความเข้ากันได้: ไม่มี DSP ในสายสัญญาณ เส้นก่อน/หลังจึงเหมือนกัน")
                    .font(.system(size: 10)).foregroundStyle(Color.orange)
            } else if !hasPre {
                Text("ยังไม่มีสัญญาณ: เล่นเพลงเพื่อดูเส้นก่อนปรับ/หลังปรับ")
                    .font(.system(size: 10)).foregroundStyle(Color.gray)
            } else if regions.isEmpty {
                Text("ไม่มีช่วงความถี่ที่ต่างกันเกิน 3 dB (EQ เรียบ หรือเปิด EQ/DSP อยู่ที่ศูนย์)")
                    .font(.system(size: 10)).foregroundStyle(Color.gray)
            } else {
                Text("ช่วงที่ต่างกันมากที่สุด (DIFFERENCE)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(Color.gray)
                ForEach(Array(regions.prefix(4).enumerated()), id: \.offset) { _, region in
                    let up: Bool = region.peakDifference >= 0
                    Text("\(up ? "▲ เพิ่ม" : "▼ ลด") \(String(format: "%+.1f", region.peakDifference)) dB ที่ \(frequencyText(Float(region.peakFrequency))) • \(region.zone.english) (\(region.zone.thai)) • ช่วง \(frequencyText(Float(region.startFrequency)))–\(frequencyText(Float(region.endFrequency)))")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(up ? Color.green : Color.red)
                }
            }
        }
        .onAppear { meters.demand.add(6) }
        .onDisappear { meters.demand.remove(6) }
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 14, height: 4)
            Text(text).font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(Color.gray)
        }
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
