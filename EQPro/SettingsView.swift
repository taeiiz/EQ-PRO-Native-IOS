import SwiftUI
import UIKit

/// Theme, display delay, performance and version information.
struct SettingsView: View {
    @EnvironmentObject private var audio: AudioEngineManager
    @EnvironmentObject private var themeStore: ThemeStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("eqpro.showThai") private var showThai: Bool = true
    @AppStorage("eqpro.spectrumStyle") private var spectrumStyle: Int = 0
    @AppStorage("eqpro.ledColumns") private var ledColumns: Int = 32
    @AppStorage("eqpro.ledSegments") private var ledSegments: Int = 14
    @AppStorage("eqpro.faderHeight") private var faderHeight: Double = 260
    @AppStorage("eqpro.keepAwake") private var keepAwake: Bool = false
    @AppStorage("eqpro.haptics") private var haptics: Bool = true
    @AppStorage("eqpro.startTab") private var startTab: String = "PLAYER"
    @AppStorage("eqpro.hiddenTabs") private var hiddenTabs: String = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    themeCard
                    customizeCard
                    tabsCard
                    delayCard
                    performanceCard
                    versionCard
                    changeLogCard
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("ตั้งค่า (SETTINGS)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("เสร็จ") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func card<Content: View>(_ title: String, _ subtitle: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15, weight: .heavy, design: .rounded))
                Text(subtitle).font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(Color.gray)
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.09))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var themeCard: some View {
        card("THEME (ธีมสี)", "ACCENT COLOR • BACKGROUND") {
            Text("สีหลัก (ACCENT)").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.gray)
            HStack(spacing: 12) {
                ForEach(AccentChoice.allCases) { choice in
                    Button { themeStore.accent = choice } label: {
                        VStack(spacing: 4) {
                            Circle().fill(choice.color).frame(width: 34, height: 34)
                                .overlay(Circle().stroke(Color.white, lineWidth: themeStore.accent == choice ? 3 : 0))
                            Text(choice.thai).font(.system(size: 8)).foregroundStyle(Color.gray).lineLimit(1).minimumScaleFactor(0.6)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("พื้นหลัง (BACKGROUND)").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.gray)
            HStack(spacing: 12) {
                ForEach(BackgroundChoice.allCases) { choice in
                    Button { themeStore.background = choice } label: {
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 8).fill(choice.color).frame(height: 34)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(themeStore.accent.color, lineWidth: themeStore.background == choice ? 3 : 1))
                            Text(choice.thai).font(.system(size: 8)).foregroundStyle(Color.gray)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var customizeCard: some View {
        card("CUSTOMIZE (ปรับแต่งแอป)", "DISPLAY • CONTROLS • BEHAVIOR") {
            Toggle("แสดงคำแปลไทยในวงเล็บ", isOn: $showThai).tint(Theme.accent)
            Text("รูปแบบกราฟสเปกตรัม (SPECTRUM STYLE)").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.gray)
            Picker("Spectrum style", selection: $spectrumStyle) {
                ForEach(SpectrumStyle.allCases) { style in
                    Text(style.english + " " + style.thai).tag(style.rawValue)
                }
            }
            .pickerStyle(.menu)
            Text("ความละเอียด LED: จำนวนคอลัมน์").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.gray)
            Picker("LED columns", selection: $ledColumns) {
                Text("24").tag(24)
                Text("32").tag(32)
                Text("48").tag(48)
            }
            .pickerStyle(.segmented)
            Text("จำนวนช่อง LED ต่อคอลัมน์").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.gray)
            Picker("LED segments", selection: $ledSegments) {
                Text("10").tag(10)
                Text("14").tag(14)
                Text("20").tag(20)
            }
            .pickerStyle(.segmented)
            Text("ความสูงเฟเดอร์ EQ (ยิ่งสูงยิ่งปรับละเอียด)").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.gray)
            Picker("Fader height", selection: $faderHeight) {
                Text("เตี้ย").tag(190.0)
                Text("ปกติ").tag(260.0)
                Text("สูง").tag(340.0)
                Text("สูงมาก").tag(420.0)
            }
            .pickerStyle(.segmented)
            Toggle("กันหน้าจอดับขณะเล่นเพลง", isOn: $keepAwake).tint(Theme.accent)
            Toggle("สั่นเบา ๆ เมื่อรีเซ็ตค่า (ดับเบิลแตะ)", isOn: $haptics).tint(Theme.accent)
            HStack {
                Text("แท็บที่เปิดตอนเริ่มแอป").font(.system(size: 11, weight: .bold))
                Spacer()
                Picker("Start tab", selection: $startTab) {
                    ForEach(AppTabs.visible(hiddenRaw: hiddenTabs), id: \.self) { tab in
                        Text(tab + " " + tabThai(tab)).tag(tab)
                    }
                }
                .pickerStyle(.menu)
            }
            Button("รีเซ็ตการตั้งค่าทั้งหมดเป็นค่าเริ่มต้น") { resetAll() }
                .font(.system(size: 11, weight: .bold))
                .tint(Color.red)
        }
    }

    private var tabsCard: some View {
        card("TABS (เลือกแท็บที่ต้องการแสดง)", "SHOW / HIDE") {
            ForEach(AppTabs.all, id: \.self) { tab in
                tabToggle(tab)
            }
        }
    }

    private func tabToggle(_ tab: String) -> some View {
        let locked: Bool = AppTabs.locked.contains(tab)
        let binding = Binding<Bool>(
            get: { !AppTabs.hidden(from: hiddenTabs).contains(tab) },
            set: { visible in
                var next: Set<String> = AppTabs.hidden(from: hiddenTabs)
                if visible { next.remove(tab) } else { next.insert(tab) }
                hiddenTabs = next.sorted().joined(separator: ",")
            }
        )
        return Toggle(isOn: binding) {
            HStack(spacing: 8) {
                Image(systemName: tabSymbol(tab)).frame(width: 18)
                Text(tab + " " + tabThai(tab)).font(.system(size: 12, weight: .semibold))
                if locked { Text("(ซ่อนไม่ได้)").font(.system(size: 9)).foregroundStyle(Color.gray) }
            }
        }
        .tint(Theme.accent)
        .disabled(locked)
    }

    private func resetAll() {
        showThai = true
        spectrumStyle = 0
        ledColumns = 32
        ledSegments = 14
        faderHeight = 260
        keepAwake = false
        haptics = true
        startTab = "PLAYER"
        hiddenTabs = ""
        audio.visualDelayMs = 0
        audio.meterRateHz = 15
        audio.soloBoostDB = 12
        themeStore.accent = .green
        themeStore.background = .black
    }

    private var delayCard: some View {
        card("DISPLAY DELAY (ดีเลย์ภาพ/มิเตอร์)", "SYNC METERS WITH LATE SOUND") {
            HStack {
                Text("ดีเลย์ภาพ").font(.system(size: 11, weight: .bold))
                Spacer()
                Text("\(Int(audio.visualDelayMs)) ms")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.accent)
            }
            ResetSlider(value: $audio.visualDelayMs, range: 0...800, defaultValue: 0)
            HStack(spacing: 10) {
                Button("AUTO จากอุปกรณ์ (\(Int(audio.reportedOutputLatencyMs)) ms)") {
                    audio.visualDelayMs = min(800, audio.reportedOutputLatencyMs.rounded())
                }
                .buttonStyle(PanelButtonStyle())
                Button("0 ms") { audio.visualDelayMs = 0 }.buttonStyle(PanelButtonStyle())
            }
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            Text("ลำโพง/หูฟังบลูทูธมักเปิดเสียงช้ากว่าภาพ 100–300 ms ทำให้ LED และกราฟขึ้นก่อนเสียง ตั้งค่านี้เพื่อหน่วงการแสดงผลให้ตรงกับเสียงที่ได้ยิน (ไม่เปลี่ยนเสียง ดับเบิลแตะลูกกลมเพื่อรีเซ็ต)")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }
    }

    private var performanceCard: some View {
        card("PERFORMANCE (ประสิทธิภาพ)", "METER UPDATE RATE") {
            Picker("Meter rate", selection: $audio.meterRateHz) {
                Text("ประหยัด 8").tag(8)
                Text("ปกติ 15").tag(15)
                Text("ลื่น 24").tag(24)
            }
            .pickerStyle(.segmented)
            Text("จำนวนครั้งต่อวินาทีที่ LED/สเปกตรัมอัปเดต ยิ่งสูงยิ่งลื่นแต่ใช้ CPU/แบตมากขึ้น แอปคำนวณสเปกตรัมเฉพาะหน้าที่เปิดดูอยู่ และหยุดเมื่อออกจากแอป")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }
    }

    private var versionCard: some View {
        card("VERSION (เวอร์ชัน)", "BUILD INFORMATION") {
            Text(BuildInfo.short)
                .font(.system(size: 18, weight: .black, design: .monospaced))
                .foregroundStyle(Theme.accent)
            Text("commit \(BuildInfo.commit) • \(BuildInfo.builtAt)")
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.gray)
            Text("หมายเลข build เพิ่มขึ้นทุกครั้งที่สร้างไฟล์ใหม่จาก GitHub Actions ใช้เทียบว่าติดตั้งรุ่นล่าสุดแล้วหรือยัง")
                .font(.system(size: 10)).foregroundStyle(.secondary)
            Button("คัดลอกข้อมูลเวอร์ชัน") { UIPasteboard.general.string = BuildInfo.detail }
                .font(.system(size: 11, weight: .bold)).tint(Theme.accent)
        }
    }

    private var changeLogCard: some View {
        card("WHAT'S NEW (มีอะไรใหม่)", "CHANGE LOG") {
            ForEach(ChangeLog.entries) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    Text("v\(entry.id) • \(entry.date)")
                        .font(.system(size: 12, weight: .heavy, design: .monospaced))
                        .foregroundStyle(entry.id == BuildInfo.version ? Theme.accent : Color.white)
                    ForEach(entry.notes, id: \.self) { note in
                        Text("• " + note).font(.system(size: 11)).foregroundStyle(Color.gray)
                    }
                }
            }
        }
    }
}
