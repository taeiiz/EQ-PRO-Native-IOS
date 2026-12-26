import SwiftUI

/// Small animated equalizer mark used in the header. Bars move only while audio is playing.
struct LogoMark: View {
    var active: Bool
    private let base: [CGFloat] = [0.35, 0.6, 0.85, 0.55, 0.75, 0.4, 0.5]

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.05, paused: !active)) { context in
            let t: Double = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2.5) {
                ForEach(0..<base.count, id: \.self) { i in
                    Capsule()
                        .fill(LinearGradient(colors: [Color(red: 0.72, green: 1.0, blue: 0.47),
                                                      Color(red: 0.0, green: 0.75, blue: 0.37)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 4, height: barHeight(i, t))
                }
            }
            .frame(width: 44, height: 28, alignment: .bottom)
        }
    }

    private func barHeight(_ index: Int, _ time: Double) -> CGFloat {
        guard active else { return max(4, 26 * base[index]) }
        let speed: Double = 2.0 + Double(index) * 0.7
        let wobble: Double = 0.5 + 0.5 * sin(time * speed + Double(index))
        let scale: CGFloat = 0.55 + 0.45 * CGFloat(wobble)
        return max(4, 26 * base[index] * scale)
    }
}

/// Thin output level strip: green to red gradient revealed up to the current peak (dBFS).
struct LevelStrip: View {
    var peakDB: Double

    var body: some View {
        GeometryReader { geo in
            let fraction: CGFloat = CGFloat(max(0.0, min(1.0, (peakDB + 60.0) / 60.0)))
            ZStack(alignment: .leading) {
                Capsule().fill(Color(white: 0.12))
                Capsule()
                    .fill(LinearGradient(colors: [Theme.accent, Color.yellow, Color.red],
                                         startPoint: .leading, endPoint: .trailing))
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: geo.size.width * fraction)
                    }
            }
            .animation(.linear(duration: 0.08), value: fraction)
        }
        .frame(height: 4)
    }
}

/// Bars drawn from the analyzer spectrum (dB values, about -90...0).
struct MiniSpectrum: View {
    var values: [Double]
    private let bars = 32

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<bars, id: \.self) { i in
                Capsule()
                    .fill(Theme.accent.opacity(0.85))
                    .frame(height: max(2, 22 * level(i)))
            }
        }
        .frame(height: 22, alignment: .bottom)
    }

    private func level(_ i: Int) -> CGFloat {
        guard !values.isEmpty else { return 0.05 }
        let index: Int = min(values.count - 1, i * values.count / bars)
        let normalized: Double = (values[index] + 90.0) / 90.0
        return CGFloat(max(0.05, min(1.0, normalized)))
    }
}

struct NowPlayingCard: View {
    @EnvironmentObject private var meters: MeterHub
    var title: String?
    var position: String?
    var playing: Bool

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14)
                    .fill(LinearGradient(colors: [Color(red: 0.05, green: 0.35, blue: 0.2),
                                                  Color(red: 0.02, green: 0.12, blue: 0.08)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: playing ? "waveform" : "music.note")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(Theme.accent)
            }
            .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 6) {
                Text(title ?? "ยังไม่ได้เลือกไฟล์")
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                if let position {
                    Text(position)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.gray)
                }
                MiniSpectrum(values: meters.spectrum)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.10))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .onAppear { meters.demand.add(0) }
        .onDisappear { meters.demand.remove(0) }
    }
}

/// SF Symbol for each tab in the tab strip.
func tabSymbol(_ tab: String) -> String {
    switch tab {
    case "PLAYER": return "music.note"
    case "MIX / EQ": return "slider.vertical.3"
    case "STUDIO": return "slider.horizontal.3"
    case "RTA": return "waveform"
    case "SIGNAL": return "waveform.path"
    case "EQ L/R": return "arrow.left.arrow.right"
    case "PARAM": return "chart.xyaxis.line"
    case "SAVED": return "tray.full"
    case "CONSOLE": return "terminal"
    case "XOVER": return "arrow.triangle.branch"
    case "PRE/POST": return "square.split.2x1"
    case "MIC LAB": return "mic"
    case "TUNE LAB": return "wand.and.stars"
    case "INFO": return "info.circle"
    default: return "circle"
    }
}

/// Short English name shown on the two-row tab grid.
func tabTitle(_ tab: String) -> String {
    switch tab {
    case "MIX / EQ": return "MIX/EQ"
    default: return tab
    }
}

/// Thai name shown under the English name.
func tabThai(_ tab: String) -> String {
    switch tab {
    case "PLAYER": return "เครื่องเล่น"
    case "MIX / EQ": return "มิกซ์/อีคิว"
    case "STUDIO": return "สตูดิโอ"
    case "RTA": return "วิเคราะห์สด"
    case "SIGNAL": return "สัญญาณ"
    case "EQ L/R": return "ซ้าย/ขวา"
    case "PARAM": return "พารามิเตอร์"
    case "SAVED": return "บันทึก"
    case "CONSOLE": return "คอนโซล"
    case "XOVER": return "ครอสโอเวอร์"
    case "PRE/POST": return "ก่อน/หลัง"
    case "MIC LAB": return "ไมค์แล็บ"
    case "TUNE LAB": return "จูนแล็บ"
    case "INFO": return "ข้อมูล"
    default: return ""
    }
}

/// All tabs. PLAYER and INFO can never be hidden, so Settings is always reachable.
enum AppTabs {
    static let all: [String] = ["PLAYER", "MIX / EQ", "STUDIO", "RTA", "SIGNAL", "EQ L/R", "PARAM", "SAVED",
                                "CONSOLE", "XOVER", "PRE/POST", "MIC LAB", "TUNE LAB", "INFO"]
    static let locked: Set<String> = ["PLAYER", "INFO"]

    static func hidden(from raw: String) -> Set<String> {
        Set(raw.split(separator: ",").map { String($0) }).subtracting(locked)
    }

    static func visible(hiddenRaw: String) -> [String] {
        let hiddenSet: Set<String> = hidden(from: hiddenRaw)
        return all.filter { !hiddenSet.contains($0) }
    }
}
