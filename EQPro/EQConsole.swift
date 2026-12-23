import SwiftUI

/// Frequency text such as "63 Hz" or "1.25 kHz".
func frequencyText(_ frequency: Float) -> String {
    if frequency >= 1000 {
        let k: Double = Double(frequency) / 1000.0
        return k == k.rounded() ? "\(Int(k)) kHz" : String(format: "%.2f kHz", k)
    }
    return frequency == frequency.rounded() ? "\(Int(frequency)) Hz" : String(format: "%.1f Hz", frequency)
}

func shortFrequencyText(_ frequency: Float) -> String {
    if frequency >= 1000 {
        let k: Double = Double(frequency) / 1000.0
        return k == k.rounded() ? "\(Int(k))k" : String(format: "%.2gk", k)
    }
    return frequency == frequency.rounded() ? "\(Int(frequency))" : String(format: "%.1f", frequency)
}

/// One vertical fader. Drag anywhere on the track; the value follows the finger directly.
struct BandFader: View {
    @EnvironmentObject private var audio: AudioEngineManager
    let index: Int
    let editingRight: Bool
    @State private var dragging = false

    private let trackHeight: CGFloat = 150
    private let thumbHeight: CGFloat = 18

    private var gain: Double {
        let values: [Double] = editingRight ? audio.rightBandGains : audio.bandGains
        return index < values.count ? values[index] : 0
    }

    private func gain(forY y: CGFloat) -> Double {
        let top: CGFloat = thumbHeight / 2
        let fraction: Double = Double((y - top) / trackHeight)
        var value: Double = (1.0 - fraction) * 24.0 - 12.0
        value = max(-12.0, min(12.0, value))
        if abs(value) < 0.25 { value = 0 }
        return (value * 10.0).rounded() / 10.0
    }

    var body: some View {
        let selected: Bool = audio.selectedEQBand == index
        let muted: Bool = audio.mutedBands.contains(index)
        let solo: Bool = audio.soloBand == index
        let thumbY: CGFloat = (1.0 - CGFloat((gain + 12.0) / 24.0)) * trackHeight
        let centerY: CGFloat = trackHeight / 2
        let fillTop: CGFloat = min(thumbY, centerY)
        let fillHeight: CGFloat = abs(thumbY - centerY)
        let accent: Color = gain >= 0 ? Color.green : Color.orange

        VStack(spacing: 4) {
            Text(String(format: "%+.1f", gain))
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(muted ? Color.red : accent)
                .onTapGesture { audio.setBand(index, gain: 0, right: editingRight) }
            ZStack(alignment: .top) {
                Capsule().fill(Color(white: 0.16)).frame(width: 6, height: trackHeight)
                    .offset(y: thumbHeight / 2)
                Rectangle().fill(Color.gray.opacity(0.6)).frame(width: 24, height: 1)
                    .offset(y: thumbHeight / 2 + centerY)
                Rectangle().fill(accent.opacity(0.85)).frame(width: 6, height: fillHeight)
                    .offset(y: thumbHeight / 2 + fillTop)
                RoundedRectangle(cornerRadius: 5)
                    .fill(muted ? Color.red : (solo ? Color.yellow : Color.white))
                    .frame(width: 30, height: thumbHeight)
                    .shadow(color: Color.black.opacity(0.5), radius: 2, y: 1)
                    .offset(y: thumbY)
            }
            .frame(width: 40, height: trackHeight + thumbHeight, alignment: .top)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !dragging {
                            dragging = true
                            audio.selectedEQBand = index
                            audio.beginBandEdit()
                        }
                        audio.setBand(index, gain: gain(forY: value.location.y), right: editingRight)
                    }
                    .onEnded { _ in
                        dragging = false
                        audio.endBandEdit()
                    }
            )
            Button { audio.selectedEQBand = index } label: {
                Text(shortFrequencyText(audio.frequencies[index]))
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(selected ? Color.black : Color.gray)
                    .frame(width: 36, height: 18)
                    .background(selected ? Color.cyan : Color(white: 0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            Text(solo ? "S" : (muted ? "M" : " "))
                .font(.system(size: 9, weight: .black, design: .monospaced))
                .foregroundStyle(solo ? Color.yellow : Color.red)
                .frame(height: 11)
        }
        .frame(width: 42)
    }
}

/// Mini map of the whole EQ curve. Drag it to scroll the faders; the frame shows what is on screen.
struct EQOverviewStrip: View {
    @EnvironmentObject private var audio: AudioEngineManager
    let editingRight: Bool
    let indices: [Int]
    let visibleCount: Int
    @Binding var scrollID: Int?

    private func gains() -> [Double] {
        let values: [Double] = editingRight ? audio.rightBandGains : audio.bandGains
        return indices.map { $0 < values.count ? values[$0] : 0 }
    }

    private func startPosition() -> Int {
        guard let id = scrollID, let position = indices.firstIndex(of: id) else { return 0 }
        return position
    }

    private func moveWindow(toCenter position: Int) {
        let maxStart: Int = max(0, indices.count - visibleCount)
        let start: Int = max(0, min(maxStart, position - visibleCount / 2))
        scrollID = indices[start]
    }

    var body: some View {
        GeometryReader { geo in
            let width: CGFloat = geo.size.width
            let height: CGFloat = geo.size.height
            let count: Int = max(1, indices.count)
            let values: [Double] = gains()
            let windowWidth: CGFloat = max(28, width * CGFloat(min(visibleCount, count)) / CGFloat(count))
            let windowX: CGFloat = width * CGFloat(startPosition()) / CGFloat(count)
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    let mid: CGFloat = size.height / 2
                    var base = Path()
                    base.move(to: CGPoint(x: 0, y: mid))
                    base.addLine(to: CGPoint(x: size.width, y: mid))
                    context.stroke(base, with: .color(Color.gray.opacity(0.5)), lineWidth: 1)
                    guard values.count > 1 else { return }
                    var line = Path()
                    var area = Path()
                    area.move(to: CGPoint(x: 0, y: mid))
                    for (i, g) in values.enumerated() {
                        let x: CGFloat = (CGFloat(i) + 0.5) / CGFloat(values.count) * size.width
                        let y: CGFloat = mid - CGFloat(g / 12.0) * (mid - 4)
                        if i == 0 { line.move(to: CGPoint(x: x, y: y)) } else { line.addLine(to: CGPoint(x: x, y: y)) }
                        area.addLine(to: CGPoint(x: x, y: y))
                    }
                    area.addLine(to: CGPoint(x: size.width, y: mid))
                    area.closeSubpath()
                    context.fill(area, with: .color(Color.green.opacity(0.25)))
                    context.stroke(line, with: .color(Color.green), lineWidth: 2)
                }
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.white.opacity(0.10))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.cyan, lineWidth: 2))
                    .frame(width: windowWidth, height: height)
                    .offset(x: windowX)
            }
            .background(Color.black.opacity(0.35))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let position: Int = Int((value.location.x / max(width, 1)) * CGFloat(count))
                        moveWindow(toCenter: max(0, min(count - 1, position)))
                    }
            )
        }
        .frame(height: 60)
    }
}

/// The whole EQ console: LED spectrum, overview bar, faders and the selected-band tools.
struct EQConsoleView: View {
    @EnvironmentObject private var audio: AudioEngineManager
    let editingRight: Bool
    @State private var scrollID: Int? = 0

    private let visibleCount = 7

    private var indices: [Int] { audio.displayBandIndices }

    private var markers: [LEDMarker] {
        var list: [LEDMarker] = []
        for band in audio.mutedBands.sorted() where band < audio.frequencies.count {
            list.append(LEDMarker(frequency: Double(audio.frequencies[band]), color: Color.red))
        }
        if let solo = audio.soloBand, solo < audio.frequencies.count {
            list.append(LEDMarker(frequency: Double(audio.frequencies[solo]), color: Color.yellow))
        }
        let selected: Int = min(max(audio.selectedEQBand, 0), audio.frequencies.count - 1)
        list.append(LEDMarker(frequency: Double(audio.frequencies[selected]), color: Color.cyan))
        return list
    }

    private func currentGain(_ band: Int) -> Double {
        let values: [Double] = editingRight ? audio.rightBandGains : audio.bandGains
        return band < values.count ? values[band] : 0
    }

    private func nudge(_ delta: Double) {
        let band: Int = audio.selectedEQBand
        let value: Double = max(-12, min(12, ((currentGain(band) + delta) * 10).rounded() / 10))
        audio.beginBandEdit()
        audio.setBand(band, gain: value, right: editingRight)
        audio.endBandEdit()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("LIVE SPECTRUM (สเปกตรัมสด) • เส้นฟ้า = ย่านที่เลือก • เหลือง = SOLO • แดง = MUTE")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.gray)
            LEDSpectrum(source: .output, markers: markers, height: 96)
            Text("EQ OVERVIEW (ภาพรวมเส้นโค้ง EQ) • ลากเพื่อเลื่อนแถบเฟเดอร์")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.gray)
            EQOverviewStrip(editingRight: editingRight, indices: indices, visibleCount: visibleCount, scrollID: $scrollID)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 4) {
                    ForEach(indices, id: \.self) { index in
                        BandFader(index: index, editingRight: editingRight)
                            .id(index)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollPosition(id: $scrollID)
            bandTools
        }
    }

    private var bandTools: some View {
        let band: Int = min(max(audio.selectedEQBand, 0), audio.frequencies.count - 1)
        let solo: Bool = audio.soloBand == band
        let muted: Bool = audio.mutedBands.contains(band)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("BAND \(band + 1) • \(frequencyText(audio.frequencies[band]))")
                    .font(.system(size: 12, weight: .black, design: .monospaced))
                    .foregroundStyle(Color.cyan)
                Text("(ย่านที่เลือก)").font(.system(size: 10)).foregroundStyle(Color.gray)
                Spacer()
                Text(String(format: "%+.1f dB", currentGain(band)))
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.green)
            }
            HStack(spacing: 8) {
                ForEach([("−0.5", -0.5), ("−0.1", -0.1), ("+0.1", 0.1), ("+0.5", 0.5)], id: \.0) { item in
                    Button(item.0) { nudge(item.1) }.buttonStyle(PanelButtonStyle())
                }
                Button("0 dB") { audio.setBand(band, gain: 0, right: editingRight) }
                    .buttonStyle(PanelButtonStyle())
            }
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            HStack(spacing: 8) {
                Button { audio.toggleSolo(band) } label: {
                    Label("SOLO (ฟังเฉพาะย่านนี้)", systemImage: solo ? "ear.fill" : "ear")
                        .font(.system(size: 11, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(solo ? Color.yellow : Color(white: 0.13))
                        .foregroundStyle(solo ? Color.black : Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                Button { audio.toggleMute(band) } label: {
                    Label("MUTE (ปิดย่านนี้)", systemImage: muted ? "speaker.slash.fill" : "speaker.slash")
                        .font(.system(size: 11, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(muted ? Color.red : Color(white: 0.13))
                        .foregroundStyle(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
            HStack {
                Text("ความกว้างย่าน (WIDTH)").font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(Color.gray)
                Picker("Width", selection: $audio.monitorWidth) {
                    Text("แคบ").tag(0)
                    Text("ปกติ").tag(1)
                    Text("กว้าง").tag(2)
                }
                .pickerStyle(.segmented)
            }
            HStack {
                Text(audio.monitorIsActive ? "มอนิเตอร์เปิดอยู่ (MONITOR ON)" : "มอนิเตอร์ปิด (MONITOR OFF)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(audio.monitorIsActive ? Color.orange : Color.gray)
                Spacer()
                Button("ล้างทั้งหมด (CLEAR)") { audio.clearMonitor() }
                    .font(.system(size: 10, weight: .bold))
                    .tint(.green)
                    .disabled(!audio.monitorIsActive)
            }
            Text("SOLO ฟังเฉพาะความถี่นั้น (band-pass 4 อันดับ) • MUTE ตัดความถี่นั้นออก (notch ซ้อน 2 ชั้น) เลือก MUTE ได้หลายย่านพร้อมกัน ใช้เพื่อฟังเท่านั้น ไม่เปลี่ยนค่า EQ ที่บันทึก และไม่ถูกบันทึกในพรีเซ็ต ปิดเมื่อเลิกใช้")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .padding(12)
        .background(Color(white: 0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
