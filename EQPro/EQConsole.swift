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

/// One vertical fader with a live LED column. Drag anywhere on the track; double-tap to reset to 0 dB.
struct BandFader: View {
    @EnvironmentObject private var audio: AudioEngineManager
    let index: Int
    let editingRight: Bool
    @State private var dragging = false

    @AppStorage("eqpro.faderHeight") private var faderHeight: Double = 260
    private var trackHeight: CGFloat { CGFloat(faderHeight) }
    private let thumbHeight: CGFloat = 20

    private var gain: Double {
        let values: [Double] = editingRight ? audio.rightBandGains : audio.bandGains
        return index < values.count ? values[index] : 0
    }

    private func gain(forY y: CGFloat) -> Double {
        let top: CGFloat = thumbHeight / 2
        let fraction: Double = Double((y - top) / trackHeight)
        var value: Double = (1.0 - fraction) * 24.0 - 12.0
        value = max(-12.0, min(12.0, value))
        if abs(value) < 0.2 { value = 0 }
        return (value * 20.0).rounded() / 20.0
    }

    var body: some View {
        let selected: Bool = audio.selectedEQBand == index
        let muted: Bool = audio.mutedBands.contains(index)
        let solo: Bool = audio.soloBand == index
        let thumbY: CGFloat = (1.0 - CGFloat((gain + 12.0) / 24.0)) * trackHeight
        let centerY: CGFloat = trackHeight / 2
        let fillTop: CGFloat = min(thumbY, centerY)
        let fillHeight: CGFloat = abs(thumbY - centerY)
        let accent: Color = gain >= 0 ? Theme.accent : Color.orange

        VStack(spacing: 4) {
            Text(String(format: "%+.2f", gain))
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(muted ? Color.red : accent)
            HStack(alignment: .top, spacing: 3) {
                BandLED(frequency: audio.frequencies[index])
                    .frame(height: trackHeight)
                    .padding(.top, thumbHeight / 2)
                ZStack(alignment: .top) {
                    Capsule().fill(Color(white: 0.16)).frame(width: 6, height: trackHeight)
                        .offset(y: thumbHeight / 2)
                    Rectangle().fill(Color.gray.opacity(0.6)).frame(width: 24, height: 1)
                        .offset(y: thumbHeight / 2 + centerY)
                    Rectangle().fill(accent.opacity(0.85)).frame(width: 6, height: fillHeight)
                        .offset(y: thumbHeight / 2 + fillTop)
                    Circle()
                        .fill(muted ? Color.red : (solo ? Color.yellow : Color.white))
                        .frame(width: thumbHeight + 6, height: thumbHeight + 6)
                        .shadow(color: Color.black.opacity(0.5), radius: 2, y: 1)
                        .offset(y: thumbY - 3)
                }
                .frame(width: 34, height: trackHeight + thumbHeight, alignment: .top)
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
                .simultaneousGesture(
                    TapGesture(count: 2).onEnded {
                        Haptics.tap()
                        audio.selectedEQBand = index
                        audio.setBand(index, gain: 0, right: editingRight)
                    }
                )
            }
            Button { audio.selectedEQBand = index } label: {
                Text(shortFrequencyText(audio.frequencies[index]))
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(selected ? Color.black : Color.gray)
                    .frame(width: 42, height: 18)
                    .background(selected ? Color.cyan : Color(white: 0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            Text(solo ? "S" : (muted ? "M" : " "))
                .font(.system(size: 9, weight: .black, design: .monospaced))
                .foregroundStyle(solo ? Color.yellow : Color.red)
                .frame(height: 11)
        }
        .frame(width: 50)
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
                    context.fill(area, with: .color(Theme.accent.opacity(0.25)))
                    context.stroke(line, with: .color(Theme.accent), lineWidth: 2)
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

/// The whole EQ console: LED spectrum with numbers, tall faders with live LEDs, the selected-band tools,
/// and the overview bar with the adjusted EQ curve at the bottom.
struct EQConsoleView: View {
    @EnvironmentObject private var audio: AudioEngineManager
    let editingRight: Bool
    @State private var scrollID: Int? = 0
    @State private var fineOffset: Double = 0
    @State private var fineCenter: Double = 0

    private let visibleCount = 6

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

    private func setGain(_ band: Int, _ value: Double) {
        let clamped: Double = max(-12, min(12, (value * 100).rounded() / 100))
        audio.setBand(band, gain: clamped, right: editingRight)
    }

    private func nudge(_ delta: Double) {
        let band: Int = audio.selectedEQBand
        audio.beginBandEdit()
        setGain(band, currentGain(band) + delta)
        audio.endBandEdit()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("LIVE SPECTRUM (สเปกตรัมสด) • เส้นฟ้า = ย่านที่เลือก • เหลือง = SOLO • แดง = MUTE")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.gray)
            LEDSpectrum(source: .output, markers: markers, height: 96, showAxis: true, showReadout: true)
            Text("FADERS (เฟเดอร์ 31 ย่าน) • แถบ LED ข้างเฟเดอร์ = ระดับเสียงจริงของแต่ละความถี่ • ดับเบิลแตะลูกกลม = รีเซ็ต 0 dB")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.gray)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 2) {
                    ForEach(indices, id: \.self) { index in
                        BandFader(index: index, editingRight: editingRight)
                            .id(index)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollPosition(id: $scrollID)
            Text("EQ OVERVIEW (ภาพรวมเส้นโค้ง EQ ที่ปรับแล้ว) • ลากเพื่อเลื่อนแถบเฟเดอร์ด้านบน")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.gray)
            EQOverviewStrip(editingRight: editingRight, indices: indices, visibleCount: visibleCount, scrollID: $scrollID)
            bandTools
        }
    }

    private var bandTools: some View {
        let band: Int = min(max(audio.selectedEQBand, 0), audio.frequencies.count - 1)
        let solo: Bool = audio.soloBand == band
        let muted: Bool = audio.mutedBands.contains(band)
        let fineBinding = Binding<Double>(
            get: { fineOffset },
            set: { newValue in
                fineOffset = newValue
                setGain(band, fineCenter + newValue)
            }
        )
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("BAND \(band + 1) • \(frequencyText(audio.frequencies[band]))")
                    .font(.system(size: 12, weight: .black, design: .monospaced))
                    .foregroundStyle(Color.cyan)
                Text("(ย่านที่เลือก)").font(.system(size: 10)).foregroundStyle(Color.gray)
                Spacer()
                Text(String(format: "%+.2f dB", currentGain(band)))
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.accent)
            }
            Text("FINE (ปรับละเอียด) ±3 dB รอบค่าปัจจุบัน • ลากแล้วปล่อยจะตั้งศูนย์กลางใหม่ • เลื่อนนิ้วออกจากรางเพื่อช้าลง")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.gray)
            ResetSlider(value: fineBinding, range: -3...3, defaultValue: 0,
                        onBegan: { fineCenter = currentGain(band); audio.beginBandEdit() },
                        onEnded: { fineOffset = 0; audio.endBandEdit() },
                        onReset: { fineOffset = 0; setGain(band, 0) })
            HStack(spacing: 6) {
                ForEach([("−1", -1.0), ("−0.5", -0.5), ("−0.1", -0.1), ("−0.05", -0.05)], id: \.0) { item in
                    Button(item.0) { nudge(item.1) }.buttonStyle(PanelButtonStyle())
                }
            }
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            HStack(spacing: 6) {
                ForEach([("+0.05", 0.05), ("+0.1", 0.1), ("+0.5", 0.5), ("+1", 1.0)], id: \.0) { item in
                    Button(item.0) { nudge(item.1) }.buttonStyle(PanelButtonStyle())
                }
                Button("0 dB") { setGain(band, 0) }.buttonStyle(PanelButtonStyle())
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
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("SOLO BOOST (ชดเชยความดัง SOLO)").font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(Color.gray)
                    Spacer()
                    Text(String(format: "+%.0f dB", audio.soloBoostDB)).font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(Theme.accent)
                }
                ResetSlider(value: $audio.soloBoostDB, range: 0...24, defaultValue: 12)
            }
            HStack {
                Text(audio.monitorIsActive ? "มอนิเตอร์เปิดอยู่ (MONITOR ON)" : "มอนิเตอร์ปิด (MONITOR OFF)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(audio.monitorIsActive ? Color.orange : Color.gray)
                Spacer()
                Button("ล้างทั้งหมด (CLEAR)") { audio.clearMonitor() }
                    .font(.system(size: 10, weight: .bold))
                    .tint(Theme.accent)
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
