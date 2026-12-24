import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var audio: AudioEngineManager
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var themeStore: ThemeStore
    @State private var showingSettings = false
    @State private var showingScanner = false
    @State private var strongFactory = true
    @State private var qrPreset: EQPreset?
    @State private var showingPresetName = false
    @State private var presetName = ""
    @State private var presetImportText = ""
    @State private var selectedTab = "PLAYER"
    @State private var selectedPreset: String?
    @State private var selectedParamBand = 0
    @State private var paramUndoFrequency: [Double]?
    @State private var paramUndoGain: [Double]?
    @State private var didCaptureParamUndo = false

    private let tabs = ["PLAYER", "MIX / EQ", "STUDIO", "RTA", "SIGNAL", "EQ L/R", "PARAM", "SAVED", "CONSOLE", "XOVER", "PRE/POST", "MIC LAB", "TUNE LAB", "INFO"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                tabBar
                ScrollView {
                    VStack(spacing: 18) {
                        if selectedTab == "PLAYER" { playerPanel }
                        if selectedTab == "MIX / EQ" { equalizerPanel }
                        if selectedTab == "SAVED" { presetsPanel }
                        if selectedTab == "INFO" { infoPanel }
                        if !["PLAYER", "MIX / EQ", "SAVED", "INFO"].contains(selectedTab) { modulePanel(selectedTab) }
                    }
                    .padding(16)
                }
            }
            .id(themeStore.revision)
            .background(Theme.background)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingSettings) {
                SettingsView()
                    .environmentObject(audio)
                    .environmentObject(themeStore)
            }
            .onChange(of: scenePhase) { _, phase in
                audio.meters.demand.setActive(phase == .active)
                if phase != .active {
                    audio.stopMicAnalysis()
                    audio.stopSignalGenerator()
                }
            }
            .alert("ข้อผิดพลาด", isPresented: Binding(
                get: { audio.errorMessage != nil },
                set: { if !$0 { audio.errorMessage = nil } }
            )) {
                Button("ตกลง", role: .cancel) { audio.errorMessage = nil }
            } message: {
                Text(audio.errorMessage ?? "เกิดข้อผิดพลาดที่ไม่ทราบสาเหตุ")
            }
            .alert("บันทึกพรีเซ็ต", isPresented: $showingPresetName) {
                TextField("ชื่อพรีเซ็ต", text: $presetName)
                Button("ยกเลิก", role: .cancel) { }
                Button("บันทึก") {
                    let name = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !name.isEmpty { audio.savePreset(named: name) }
                    presetName = ""
                }
            } message: {
                Text("บันทึกค่า EQ 31 แบนด์และ Master Gain ปัจจุบัน")
            }
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    LogoMark(active: audio.isPlaying)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("EQ PRO").font(.system(size: 22, weight: .black, design: .rounded))
                        Text(BuildInfo.short)
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .foregroundStyle(.gray)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
                .layoutPriority(1)
                // Play / pause and the song title, small and always visible.
                Button { audio.togglePlayback() } label: {
                    Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.black)
                        .frame(width: 28, height: 28)
                        .background(Theme.accent)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(audio.queue.isEmpty && audio.currentFileName == nil)
                VStack(alignment: .leading, spacing: 1) {
                    Text(audio.currentFileName ?? "ยังไม่ได้เลือกไฟล์")
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(audio.isPlaying ? "PLAYING" : "STANDBY")
                        .font(.system(size: 7, weight: .bold, design: .monospaced))
                        .foregroundStyle(audio.isPlaying ? Theme.accent : Color.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { showingSettings = true } label: {
                    Image(systemName: "gearshape.fill").font(.system(size: 15)).foregroundStyle(Color.gray)
                }
                Button { audio.isMuted.toggle() } label: {
                    Image(systemName: audio.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .foregroundStyle(audio.isMuted ? Color.red : Theme.accent)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 10)
            LiveLevelStrip()
                .padding(.horizontal, 18)
                .padding(.bottom, 12)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                tabBar
                ScrollView {
                    VStack(spacing: 18) {
                        if selectedTab == "PLAYER" { playerPanel }
                        if selectedTab == "MIX / EQ" { equalizerPanel }
                        if selectedTab == "SAVED" { presetsPanel }
                        if selectedTab == "INFO" { infoPanel }
                        if !["PLAYER", "MIX / EQ", "SAVED", "INFO"].contains(selectedTab) { modulePanel(selectedTab) }
                    }
                    .padding(16)
                }
            }
            .id(themeStore.revision)
            .background(Theme.background)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingSettings) {
                SettingsView()
                    .environmentObject(audio)
                    .environmentObject(themeStore)
            }
            .onChange(of: scenePhase) { _, phase in
                audio.meters.demand.setActive(phase == .active)
                if phase != .active {
                    audio.stopMicAnalysis()
                    audio.stopSignalGenerator()
                }
            }
            .alert("ข้อผิดพลาด", isPresented: Binding(
                get: { audio.errorMessage != nil },
                set: { if !$0 { audio.errorMessage = nil } }
            )) {
                Button("ตกลง", role: .cancel) { audio.errorMessage = nil }
            } message: {
                Text(audio.errorMessage ?? "เกิดข้อผิดพลาดที่ไม่ทราบสาเหตุ")
            }
            .alert("บันทึกพรีเซ็ต", isPresented: $showingPresetName) {
                TextField("ชื่อพรีเซ็ต", text: $presetName)
                Button("ยกเลิก", role: .cancel) { }
                Button("บันทึก") {
                    let name = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !name.isEmpty { audio.savePreset(named: name) }
                    presetName = ""
                }
            } message: {
                Text("บันทึกค่า EQ 31 แบนด์และ Master Gain ปัจจุบัน")
            }
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
        HStack {
            HStack(spacing: 10) {
                LogoMark(active: audio.isPlaying)
                VStack(alignment: .leading, spacing: 3) {
                    Text("EQ PRO").font(.system(size: 25, weight: .black, design: .rounded))
                    Text(th("NATIVE AUDIO PROCESSOR")).font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.gray)
                }
            }
            Spacer()
            Circle().fill(audio.isPlaying ? Theme.accent : .gray).frame(width: 8, height: 8)
            Text(audio.isPlaying ? "PLAYING" : "STANDBY")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(audio.isPlaying ? Theme.accent : .secondary)
            Button { audio.isMuted.toggle() } label: {
                Image(systemName: audio.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .foregroundStyle(audio.isMuted ? Color.red : Theme.accent).padding(.leading, 8)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 10)
        LiveLevelStrip()
            .padding(.horizontal, 18)
            .padding(.bottom, 12)
        }
    }

    private var tabBar: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
            ForEach(tabs, id: \.self) { tab in
                Button {
                    if selectedTab == "MIC LAB" && tab != "MIC LAB" { audio.stopMicAnalysis() }
                    if selectedTab == "SIGNAL" && tab != "SIGNAL" { audio.stopSignalGenerator() }
                    selectedTab = tab
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: tabSymbol(tab)).font(.system(size: 12, weight: .bold))
                        Text(tabTitle(tab))
                            .font(.system(size: 8, weight: .black, design: .monospaced))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(tabThai(tab))
                            .font(.system(size: 8, weight: .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .foregroundStyle(selectedTab == tab ? Color.black : Color.gray)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(selectedTab == tab ? Theme.accent : Color(white: 0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(Color(white: 0.045))
    }

    @ViewBuilder
    private func modulePanel(_ module: String) -> some View {
        switch module {
        case "STUDIO": studioPanel
        case "RTA": analyzerPanel(title: "REAL-TIME ANALYZER", subtitle: th("REAL OUTPUT • FFT 8192"), source: .output)
        case "SIGNAL": signalPanel
        case "EQ L/R": stereoPanel
        case "PARAM": parametricPanel
        case "CONSOLE": consolePanel
        case "XOVER": crossoverPanel
        case "PRE/POST": prePostPanel
        case "MIC LAB": micPanel
        case "TUNE LAB": tunePanel
        default: Text("โมดูลไม่พร้อมใช้งาน").panel()
        }
    }

    private var studioPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle(th("STUDIO PROCESSING"), subtitle: th("HPF / LPF • DYNAMICS • TRIM • STREAM CHECK"))
            Toggle(th("DSP ON / OFF (bypass EQ + FX)"), isOn: $audio.dspEnabled).tint(Theme.accent)
            Toggle(th("Crossover filters"), isOn: $audio.crossoverEnabled).tint(Theme.accent)
            valueSlider(th("HIGH-PASS"), value: $audio.hpfFrequency, range: 20...2000, unit: "Hz", defaultValue: 20)
            valueSlider(th("LOW-PASS"), value: $audio.lpfFrequency, range: 1000...20000, unit: "Hz", defaultValue: 20000)
            Divider().overlay(.gray.opacity(0.3))
            Toggle(th("Dynamics processor"), isOn: $audio.compressorEnabled).tint(Theme.accent)
            valueSlider(th("THRESHOLD"), value: $audio.compressorThreshold, range: -60...0, unit: "dB", defaultValue: -18)
            valueSlider(th("HEADROOM"), value: $audio.compressorHeadroom, range: 0...10, unit: "dB", defaultValue: 2)
            valueSlider(th("TRIM"), value: $audio.trimGain, range: -12...12, unit: "dB", defaultValue: 0)
            Toggle("SAFE AUTO TRIM (ลด Trim เมื่อพีคใกล้ 0 dBFS)", isOn: $audio.autoTrimEnabled).tint(Theme.accent)
            if audio.autoTrimEnabled {
                Text(audio.autoTrimActive ? "กำลังลดระดับเสียงเพื่อกันพีคเกิน" : "เฝ้าระวังพีค ปรับ Trim ได้ -12 ถึง 0 dB")
                    .font(.system(size: 10)).foregroundStyle(audio.autoTrimActive ? Color.orange : Color.gray)
            }
            HStack {
                Button("Smart EQ • 6 วินาที") { audio.smartEQFromOutput() }.buttonStyle(PanelButtonStyle(primary: true)).disabled(audio.isSmartEQAnalyzing)
                Button(th("Stream Check")) { audio.startStreamCheck() }.buttonStyle(PanelButtonStyle())
            }
            if audio.isSmartEQAnalyzing {
                ProgressView(value: audio.smartEQProgress).tint(Theme.accent)
                Text("กำลังวิเคราะห์ Smart EQ: \(Int(audio.smartEQProgress * 6)) / 6 วินาที")
                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.accent)
            }
            HStack {
                Text(th("STREAM SOURCE"))
                Spacer()
                Picker("Source", selection: $audio.streamServiceLabel) {
                    Text(th("Local File")).tag("Local File")
                    Text(th("Browser Audio")).tag("Browser Audio")
                    Text(th("External Input")).tag("External Input")
                }.pickerStyle(.menu).tint(Theme.accent)
            }
            Text(audio.isStreamChecking ? "กำลังเก็บตัวอย่างระดับเสียง…" : "\(audio.streamServiceLabel) • ค่าเฉลี่ยล่าสุด: \(audio.streamCheckAverage, specifier: "%.1f") dBFS")
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.accent)
            Text("STREAM SOURCE เป็นป้ายกำกับผลวัดเท่านั้น ยังไม่ได้รับเสียงจาก Spotify / YouTube หรือแอปอื่น")
                .font(.system(size: 10)).foregroundStyle(.orange)
            Button("คืนค่า Studio") { audio.crossoverEnabled = false; audio.compressorEnabled = false; audio.trimGain = 0; audio.hpfFrequency = 20; audio.lpfFrequency = 20000 }
                .tint(Theme.accent)
        }.panel()
    }

    private var prePostPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle(th("PRE / POST ANALYZER"), subtitle: th("PRE-GRAPHIC EQ vs POST-MASTER • FFT 8192"))
            HStack {
                Toggle(th("Peak Hold"), isOn: $audio.rtaPeakHoldEnabled).tint(Theme.accent)
                Toggle(th("Average"), isOn: $audio.rtaAverageEnabled).tint(Theme.accent)
                Button(th("Clear Peak")) { audio.clearPeakHold() }.font(.system(size: 10)).tint(Theme.accent)
            }
            Text("PRE • ก่อน Parametric / Crossover / Master") .font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(.cyan)
            LEDSpectrum(source: .pre, height: 88)
            Text("POST • หลัง Master Output") .font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(Theme.accent)
            LEDSpectrum(source: .output, height: 88)
            if audio.rtaAverageEnabled {
                Text(th("AVERAGED POST")) .font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.cyan)
                LEDSpectrum(source: .average, height: 88)
            }
            if audio.rtaPeakHoldEnabled {
                Text(th("PEAK HOLD")) .font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.orange)
                LEDSpectrum(source: .peakHold, height: 88)
            }
            Text("ทั้งสองกราฟมาจาก Audio Tap จริงและใช้ FFT 8192 จุด โดย PRE tap อยู่ก่อนโมดูล L/R DSP (สัญญาณต้นฉบับก่อน EQ) ส่วน POST tap อยู่ที่ Main Mixer (เอาต์พุตหลังประมวลผลทั้งหมด)")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }.panel()
    }

    private var signalPanel: some View {
        let sine: Bool = audio.signalType != "Pink Noise"
        let toneMarkers: [LEDMarker] = sine ? [LEDMarker(frequency: audio.signalFrequency, color: Color.cyan)] : []
        return VStack(alignment: .leading, spacing: 12) {
            sectionTitle(th("SIGNAL GENERATOR"), subtitle: th("SINE / PINK NOISE TEST SOURCE"))
            LEDSpectrum(source: .output, markers: toneMarkers, height: 84)
            Picker("Signal type", selection: $audio.signalType) { Text(th("Sine")).tag("Sine"); Text(th("Pink Noise")).tag("Pink Noise") }.pickerStyle(.segmented)
            valueSlider(th("SINE FREQUENCY"), value: $audio.signalFrequency, range: 20...20000, unit: "Hz", defaultValue: 1000)
                .disabled(audio.signalType == "Pink Noise")
            valueSlider(th("OUTPUT LEVEL"), value: $audio.signalLevel, range: -60...0, unit: "dBFS", defaultValue: -20)
            HStack {
                Button("เริ่มสัญญาณ") { audio.startSignalGenerator() }.buttonStyle(PanelButtonStyle(primary: true))
                Button("หยุดสัญญาณ") { audio.stopSignalGenerator() }.buttonStyle(PanelButtonStyle())
            }
            Text(audio.isSignalRunning ? "กำลังสร้าง Sine Wave จริงผ่าน AVAudioSourceNode" : "Signal Generator หยุดอยู่")
                .font(.system(size: 11)).foregroundStyle(audio.isSignalRunning ? Theme.accent : .secondary)
        }.panel()
    }

    private var stereoPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(th("STEREO / EQ L-R"), subtitle: th("LINK • CHANNEL MODE • OUTPUT METER"))
            Picker("Listen", selection: $audio.listenMode) {
                ForEach(ListenMode.allCases) { mode in Text(mode.label).tag(mode) }
            }
            .pickerStyle(.segmented)
            Toggle("ส่งช่อง L/R ที่เลือกออกทั้งสองข้าง (MIRROR)", isOn: $audio.listenMirror).tint(Theme.accent)
                .font(.system(size: 11, weight: .semibold))
            Text("LISTEN (โหมดฟัง): Mono = L+R • Side = L−R • Left = ได้ยินเฉพาะลำโพงซ้าย (ขวาเงียบ) • Right = ได้ยินเฉพาะลำโพงขวา (ซ้ายเงียบ) เปิด MIRROR เพื่อส่งช่องที่เลือกออกทั้งสองข้าง ลำโพงบลูทูธตัวเดียวมักเป็นโมโน จึงแยกซ้าย/ขวาไม่ได้ ใช้หูฟังสเตอริโอเพื่อทดสอบ กลับ Stereo เมื่อใช้งานเสร็จ")
                .font(.system(size: 10)).foregroundStyle(.secondary)
            HStack { LiveMeter(title: th("OUTPUT RMS"), kind: .rms); LiveMeter(title: th("PEAK"), kind: .peak) }
            LiveMeter(title: th("STEREO CORRELATION"), kind: .correlation)
            Text(th("CHANNEL ANALYSIS • FFT 8192")).font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(.secondary)
            Text(th("LEFT (L)")).font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.cyan)
            LEDSpectrum(source: .left, height: 88, showAxis: false, showReadout: true)
            Text(th("RIGHT (R)")).font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.orange)
            LEDSpectrum(source: .right, height: 88, showAxis: true, showReadout: true)
            Text(audio.outputChannelCount >= 2
                 ? "แสดง FFT แยกจากช่องเอาต์พุต L/R จริง ปิด LINK แล้วเลือกช่อง L หรือ R ที่แท็บ MIX / EQ เพื่อปรับ Graphic EQ แยกอิสระ"
                 : "เอาต์พุตปัจจุบันเป็นโมโน กราฟ L/R จะแสดงข้อมูลเดียวกัน ไม่ใช่สัญญาณสเตอริโอแยกช่อง")
                .font(.system(size: 11)).foregroundStyle(.orange)
            Toggle(th("LINK L/R"), isOn: $audio.eqLinked).tint(Theme.accent)
            Picker("Edit channel", selection: $audio.eqEditsRight) {
                Text(th("EDIT L")).tag(false)
                Text(th("EDIT R")).tag(true)
            }
            .pickerStyle(.segmented)
            .disabled(audio.eqLinked)
            HStack(spacing: 10) {
                Button(th("COPY L→R")) { audio.copyEQChannel(fromLeft: true) }
                Button(th("COPY R→L")) { audio.copyEQChannel(fromLeft: false) }
            }
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .tint(.cyan)
            .disabled(audio.eqLinked)
            Button(th("FLAT Graphic EQ")) { audio.resetEQ() }.tint(Theme.accent)
        }.panel()
    }

    private func openAudioPicker() {
        audio.logEvent("picker: open (files)")
        let shown = DocumentPicker.present(types: Self.audioImportTypes, asCopy: true, multiple: true, onPick: { urls in
            audio.logEvent("picker: picked \(urls.count) file(s)")
            audio.importAudios(from: urls)
        }, onCancel: {
            audio.logEvent("picker: cancelled")
        })
        if !shown { audio.errorMessage = "เปิดหน้าต่างเลือกไฟล์ไม่ได้" }
    }

    private func openFolderPicker() {
        audio.logEvent("picker: open (folder)")
        let shown = DocumentPicker.present(types: [UTType.folder], asCopy: false, multiple: false, onPick: { urls in
            audio.logEvent("picker: folder picked")
            if let folder = urls.first { audio.importFolder(folder) }
        }, onCancel: {
            audio.logEvent("picker: cancelled")
        })
        if !shown { audio.errorMessage = "เปิดหน้าต่างเลือกโฟลเดอร์ไม่ได้" }
    }

    private static let audioImportTypes: [UTType] = {
        // Native AVFoundation formats. The picker also accepts generic audio UTTypes
        // supplied by Files providers (including cloud-backed documents).
        var types: [UTType] = [.audio, .mp3, .mpeg4Audio, .wav, .aiff]
        for ext in ["aac", "aifc", "caf", "flac", "m4a", "alac", "mp4"] {
            if let type = UTType(filenameExtension: ext), !types.contains(type) {
                types.append(type)
            }
        }
        return types
    }()

    private func bandDisplayValue(_ index: Int) -> Double {
        editingRightChannel ? audio.rightBandGains[index] : audio.bandGains[index]
    }

    private var editingRightChannel: Bool { audio.eqEditsRight && !audio.eqLinked }

    private var paramLEDMarkers: [LEDMarker] {
        var list: [LEDMarker] = []
        let count: Int = min(4, audio.paramFrequency.count)
        for index in 0..<count {
            let color: Color = index == selectedParamBand ? Color.cyan : Color.gray
            list.append(LEDMarker(frequency: audio.paramFrequency[index], color: color))
        }
        return list
    }

    private var crossoverLEDMarkers: [LEDMarker] {
        var list: [LEDMarker] = []
        if audio.hpfFrequency > 20 { list.append(LEDMarker(frequency: audio.hpfFrequency, color: Color.orange)) }
        if audio.lpfFrequency < 20000 { list.append(LEDMarker(frequency: audio.lpfFrequency, color: Color.blue)) }
        return list
    }

    /// Double-tap on a graph dot: that band goes back to its default frequency, 0 dB and Q 1.
    private func resetParamBand(_ index: Int) {
        let defaults: [Double] = [100, 500, 2500, 8000]
        var f: [Double] = audio.paramFrequency
        var g: [Double] = audio.paramGain
        var q: [Double] = audio.paramQ
        guard index < f.count, index < g.count, index < q.count else { return }
        f[index] = defaults[min(index, 3)]
        g[index] = 0
        q[index] = 1
        audio.paramFrequency = f
        audio.paramGain = g
        audio.paramQ = q
    }

    private var parametricPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { sectionTitle(th("PARAMETRIC EQ"), subtitle: th("4 PEAKING FILTERS • INDEPENDENT L/R")); Spacer(); Toggle(th("ON"), isOn: $audio.paramEnabled).labelsHidden().tint(Theme.accent) }
            HStack(spacing: 12) {
                Toggle(th("LINK L/R"), isOn: $audio.paramLinked).tint(Theme.accent)
                Picker("Edit channel", selection: $audio.paramEditsRight) {
                    Text("L").tag(false)
                    Text("R").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 90)
                .disabled(audio.paramLinked)
            }
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            Picker("Band", selection: $selectedParamBand) { ForEach(0..<4, id: \.self) { Text("P\($0 + 1)").tag($0) } }.pickerStyle(.segmented)
            LEDSpectrum(source: .output, markers: paramLEDMarkers, height: 72)
            paramResponseGraph
                .frame(height: 190)
            HStack {
                Text("ลากจุด P\(selectedParamBand + 1) เพื่อปรับ Frequency / Gain")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                Spacer()
                Button(th("UNDO")) {
                    if let f = paramUndoFrequency, let g = paramUndoGain {
                        audio.paramFrequency = f
                        audio.paramGain = g
                        paramUndoFrequency = nil
                        paramUndoGain = nil
                    }
                }
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .tint(.orange)
                .disabled(paramUndoFrequency == nil || paramUndoGain == nil)
            }
            valueSlider(th("FREQUENCY"), value: Binding(get: { audio.paramFrequency[selectedParamBand] }, set: { var v = audio.paramFrequency; v[selectedParamBand] = $0; audio.paramFrequency = v }), range: 20...20000, unit: "Hz", defaultValue: [100.0, 500.0, 2500.0, 8000.0][min(max(selectedParamBand, 0), 3)])
            valueSlider(th("GAIN"), value: Binding(get: { audio.paramGain[selectedParamBand] }, set: { var v = audio.paramGain; v[selectedParamBand] = $0; audio.paramGain = v }), range: -12...12, unit: "dB", defaultValue: 0)
            valueSlider(th("Q / BANDWIDTH"), value: Binding(get: { audio.paramQ[selectedParamBand] }, set: { var v = audio.paramQ; v[selectedParamBand] = $0; audio.paramQ = v }), range: 0.1...5, unit: "Q", defaultValue: 1)
            Button(th("FLAT PARAM")) { audio.paramGain = [0,0,0,0] }.tint(Theme.accent)
            Text("P1–P4 ทำงานต่อจาก Graphic EQ ในโมดูล DSP เดียวกัน ปิด LINK L/R แล้วเลือก L หรือ R เพื่อปรับแยกช่อง; ค่าความถี่ Gain และ Q เปลี่ยนฟิลเตอร์จริง")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }.panel()
    }

    private var paramResponseGraph: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let left: CGFloat = 8
            let right = size.width - 8
            let top: CGFloat = 12
            let bottom = size.height - 18
            let plotWidth = max(1, right - left)
            let plotHeight = max(1, bottom - top)
            let points = (0..<241).map { step -> CGPoint in
                let x = CGFloat(step) / 240
                let frequency = 20.0 * pow(1000.0, Double(x))
                var gain: Double = 0
                for index in 0..<4 {
                    let q: Double = max(0.1, audio.paramQ[index])
                    let centre: Double = max(20, audio.paramFrequency[index])
                    let distance: Double = log2(frequency / centre)
                    let scaled: Double = distance * q * 1.8
                    let weight: Double = exp(-0.5 * scaled * scaled)
                    gain += audio.paramGain[index] * weight
                }
                let y = top + CGFloat(12 - max(-12, min(12, gain))) / 24 * plotHeight
                return CGPoint(x: left + x * plotWidth, y: y)
            }
            ZStack {
                RoundedRectangle(cornerRadius: 9).fill(Color(white: 0.055))
                Path { path in
                    for db in [-12.0, -6.0, 0.0, 6.0, 12.0] {
                        let y = top + CGFloat(12 - db) / 24 * plotHeight
                        path.move(to: CGPoint(x: left, y: y))
                        path.addLine(to: CGPoint(x: right, y: y))
                    }
                    for fraction in [0.0, 0.25, 0.5, 0.75, 1.0] {
                        let x = left + CGFloat(fraction) * plotWidth
                        path.move(to: CGPoint(x: x, y: top))
                        path.addLine(to: CGPoint(x: x, y: bottom))
                    }
                }.stroke(Color.gray.opacity(0.22), lineWidth: 1)
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: first)
                    for point in points.dropFirst() { path.addLine(to: point) }
                }.stroke(Theme.accent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                ForEach(0..<4, id: \.self) { index in
                    let xValue = log10(max(20, min(20000, audio.paramFrequency[index])) / 20) / 3
                    let yValue = (12 - audio.paramGain[index]) / 24
                    Circle()
                        .fill(index == selectedParamBand ? Color.white : Theme.accent)
                        .overlay(Circle().stroke(Theme.accent, lineWidth: 2))
                        .frame(width: index == selectedParamBand ? 13 : 10, height: index == selectedParamBand ? 13 : 10)
                        .position(x: left + CGFloat(xValue) * plotWidth, y: top + CGFloat(yValue) * plotHeight)
                        .contentShape(Rectangle().size(width: 34, height: 34))
                        .simultaneousGesture(TapGesture(count: 2).onEnded { resetParamBand(index) })
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("paramGraph"))
                            .onChanged { value in
                                if !didCaptureParamUndo {
                                    paramUndoFrequency = audio.paramFrequency
                                    paramUndoGain = audio.paramGain
                                    didCaptureParamUndo = true
                                }
                                selectedParamBand = index
                                let x = min(max(left, value.location.x), right)
                                let y = min(max(top, value.location.y), bottom)
                                let normalizedX = Double((x - left) / plotWidth)
                                let frequency = 20.0 * pow(1000.0, normalizedX)
                                let gain = 12.0 - Double((y - top) / plotHeight) * 24.0
                                var frequencies = audio.paramFrequency
                                var gains = audio.paramGain
                                frequencies[index] = min(20000, max(20, frequency))
                                gains[index] = min(12, max(-12, gain))
                                audio.paramFrequency = frequencies
                                audio.paramGain = gains
                            }
                            .onEnded { _ in didCaptureParamUndo = false }
                        )
                }
                VStack {
                    HStack { Text("+12 dB"); Spacer(); Text("0 dB"); Spacer(); Text("-12 dB") }
                    Spacer()
                    HStack { Text("20 Hz"); Spacer(); Text("1 kHz"); Spacer(); Text("20 kHz") }
                }
                .font(.system(size: 8, weight: .medium, design: .monospaced))
                .foregroundStyle(.gray)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .allowsHitTesting(false)
            }
            .coordinateSpace(name: "paramGraph")
        }
    }

    private var consolePanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(th("DSP CONSOLE"), subtitle: th("LIVE SIGNAL CHAIN"))
            consoleRow(th("FILE PLAYER"), active: audio.currentFileName != nil, detail: audio.currentFileName ?? "No source")
            consoleRow(th("31-BAND GRAPHIC EQ"), active: audio.isEQEnabled, detail: "AVAudioUnitEQ")
            consoleRow(th("PARAMETRIC EQ"), active: audio.paramEnabled, detail: "4 bands")
            consoleRow(th("CROSSOVER FILTER"), active: audio.crossoverEnabled, detail: "HPF / LPF")
            consoleRow(th("DYNAMICS"), active: audio.compressorEnabled, detail: "Dynamics processor")
            consoleRow(th("MASTER OUTPUT"), active: !audio.isMuted, detail: String(format: "%+.1f dB", audio.masterGain + audio.trimGain))
            HStack { LiveMeter(title: th("RMS"), kind: .rms); LiveMeter(title: th("PEAK"), kind: .peak) }
        }.panel()
    }

    private var crossoverPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(th("CROSSOVER"), subtitle: th("LINKWITZ–RILEY LR4 • 24 DB/OCT"))
            LEDSpectrum(source: .output, markers: crossoverLEDMarkers, height: 72)
            Toggle(th("XOVER ON"), isOn: $audio.crossoverEnabled).tint(Theme.accent)
            valueSlider(th("HPF CUT"), value: $audio.hpfFrequency, range: 20...2000, unit: "Hz", defaultValue: 20)
            valueSlider(th("LPF CUT"), value: $audio.lpfFrequency, range: 1000...20000, unit: "Hz", defaultValue: 20000)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach([(70.0, 1800.0), (80, 2000), (90, 2200), (100, 2400), (120, 3200), (150, 4000), (20, 20000)], id: \.0) { pair in
                        Button(pair.1 >= 20000 ? "FULL" : "\(Int(pair.0)) / \(Int(pair.1))") {
                            audio.hpfFrequency = pair.0
                            audio.lpfFrequency = pair.1
                        }
                        .buttonStyle(PanelButtonStyle())
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                    }
                }
            }
            HStack {
                Toggle(th("Ø INVERT L"), isOn: $audio.polarityLeftInverted).tint(.orange)
                Toggle(th("Ø INVERT R"), isOn: $audio.polarityRightInverted).tint(.orange)
            }
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            consoleRow(th("OUTPUT ROUTE"), active: audio.outputChannelCount > 0, detail: audio.outputRouteName)
            consoleRow(th("AVAILABLE CHANNELS"), active: audio.outputChannelCount >= 6, detail: "\(audio.outputChannelCount) channels")
            Text("HPF และ LPF เป็น Linkwitz–Riley 4th order (LR4) จากโมดูล DSP ที่รวมแล้ว ยังไม่ได้วัด phase/ผลเสียงบนอุปกรณ์จริง และยังไม่มี routing แยกเอาต์พุตหลายช่อง แม้ฮาร์ดแวร์รายงานว่ามี 6 ช่องก็ตาม")
                .font(.system(size: 11)).foregroundStyle(.orange)
        }.panel()
    }

    private var micPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(th("MIC LAB"), subtitle: th("LIVE MICROPHONE INPUT LEVEL"))
            Picker("Analysis mode", selection: $audio.micAnalysisMode) {
                ForEach(["Stereo", "Mono", "Side", "Left", "Right"], id: \.self) { Text($0).tag($0) }
            }.pickerStyle(.segmented)
            Text("โหมดนี้เลือกสัญญาณสำหรับการวิเคราะห์เท่านั้น ยังไม่ส่งเสียงไมค์ออกลำโพง (ไม่มี live monitor)")
                .font(.system(size: 10)).foregroundStyle(.orange)
            HStack {
                Circle().fill(audio.isMicRunning ? Theme.accent : .gray).frame(width: 8, height: 8)
                Text(audio.isMicRunning ? "MIC ACTIVE" : "MIC OFF").font(.system(size: 11, weight: .bold, design: .monospaced))
                Spacer()
                LiveMeter(title: th("MIC"), kind: .micRMS).frame(width: 110)
            }
            HStack {
                Button("เปิดไมโครโฟน") { audio.startMicAnalysis() }.buttonStyle(PanelButtonStyle(primary: true))
                Button("หยุด") { audio.stopMicAnalysis() }.buttonStyle(PanelButtonStyle())
            }
            MicSpectrumView()
            Text(th("MIC 31-POINT SPECTRUM")) .font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.secondary)
            HStack {
                Button("1 · เก็บเสียงต้นแบบ • 6s") { audio.captureReferenceTone() }.buttonStyle(PanelButtonStyle()).disabled(!audio.isMicRunning || audio.isCapturingReference || audio.isAnalyzingMatch)
                Button("2 · วิเคราะห์เพลง • 6s") { audio.analyzeReferenceMatch() }.buttonStyle(PanelButtonStyle()).disabled(!audio.isMicRunning || audio.referenceSpectrum == nil || audio.isCapturingReference || audio.isAnalyzingMatch)
            }
            if audio.isCapturingReference || audio.isAnalyzingMatch {
                ProgressView(value: audio.micAnalysisProgress).tint(Theme.accent)
                Text(audio.isCapturingReference ? "กำลังเก็บ Reference 6 วินาที" : "กำลังวิเคราะห์ Source 6 วินาที")
                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.accent)
                Button("ยกเลิกการวิเคราะห์") { audio.cancelMicReferenceOperation() }.tint(.orange)
            }
            valueSlider(th("MATCH STRENGTH"), value: $audio.matchStrength, range: 0...1, unit: "×", defaultValue: 0.6)
            Button("ใช้ค่า EQ ที่คำนวณได้") { audio.applyReferenceMatch() }.buttonStyle(PanelButtonStyle(primary: true)).disabled(!audio.matchReady)
            Text(audio.referenceSpectrum == nil ? "ยังไม่มี Reference" : "เก็บ Reference แล้ว • Match จำกัด ±4 dB ต่อแบนด์")
                .font(.system(size: 10)).foregroundStyle(Theme.accent)
            Text("วัดระดับ RMS และสเปกตรัม 31 จุดจากไมโครโฟนจริง ไม่ใช่ dB SPL ที่สอบเทียบ ไม่มีการส่งเสียงไมค์ออกลำโพง และต้องกดหยุดเมื่อเลิกใช้งาน")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }.panel()
    }

    private var tunePanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(th("TUNE LAB / SCENE MEMORY"), subtitle: th("A/B RECALL • STEREO FIELD"))
            HStack { LiveMeter(title: th("RMS"), kind: .rms); LiveMeter(title: th("PEAK"), kind: .peak) }
            LiveMeter(title: th("STEREO CORRELATION"), kind: .correlation)
            HStack {
                Button("เก็บ Scene A") { audio.saveSceneA() }.buttonStyle(PanelButtonStyle())
                Button("เรียก A") { audio.recallSceneA() }.buttonStyle(PanelButtonStyle(primary: true))
            }
            HStack {
                Button("เก็บ Scene B") { audio.saveSceneB() }.buttonStyle(PanelButtonStyle())
                Button("เรียก B") { audio.recallSceneB() }.buttonStyle(PanelButtonStyle(primary: true))
            }
            Text("Scene A/B บันทึกค่า Graphic EQ, Parametric EQ, HPF/LPF, Dynamics และ Gain ลง UserDefaults เพื่อเรียกใช้ภายหลัง")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }.panel()
    }

    private func analyzerPanel(title: String, subtitle: String, source: SpectrumSource) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(title, subtitle: subtitle)
            HStack { LiveMeter(title: th("RMS"), kind: .rms); LiveMeter(title: th("PEAK"), kind: .peak) }
            HStack {
                Toggle(th("Peak Hold"), isOn: $audio.rtaPeakHoldEnabled).tint(Theme.accent)
                Toggle(th("Average"), isOn: $audio.rtaAverageEnabled).tint(Theme.accent)
                Button(th("Clear")) { audio.clearPeakHold() }.font(.system(size: 10)).tint(Theme.accent)
            }
            LEDSpectrum(source: source, height: 112, showAxis: true, showReadout: true)
            Text("PRE / POST (ก่อน-หลังปรับ EQ) • เส้นขาว = ก่อนปรับ • เส้นสี = หลังปรับ • แรเงา = ช่วงที่ต่างกัน ≥ 3 dB")
                .font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.secondary)
            RTADiffView(height: 200)
            if audio.rtaAverageEnabled {
                Text(th("AVERAGE")).font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.cyan)
                LEDSpectrum(source: .average, height: 88)
            }
            if audio.rtaPeakHoldEnabled {
                Text(th("PEAK HOLD")).font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.orange)
                LEDSpectrum(source: .peakHold, height: 88)
            }
            Text("แสดงสเปกตรัมจาก FFT 8192 จุดของบัฟเฟอร์เสียงเอาต์พุตจริง ย่อเป็น 64 แถบความถี่ลอการิทึม ไม่ใช่ค่า dB SPL ที่สอบเทียบ")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }.panel()
    }

    private func valueSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, unit: String,
                             defaultValue: Double? = nil) -> some View {
        let logarithmic: Bool = unit == "Hz" && range.lowerBound > 0
        let fallback: Double = range.contains(0) ? 0 : range.lowerBound
        let valueText: String = unit == "Hz" ? frequencyText(Float(value.wrappedValue)) : String(format: "%.2f", value.wrappedValue) + " " + unit
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 10, weight: .bold, design: .monospaced))
                Spacer()
                Text(valueText).font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(Theme.accent)
            }
            ResetSlider(value: value, range: range, defaultValue: defaultValue ?? fallback, logarithmic: logarithmic)
        }
    }


    private func consoleRow(_ title: String, active: Bool, detail: String) -> some View {
        HStack { Circle().fill(active ? Theme.accent : .gray).frame(width: 7, height: 7); Text(title).font(.system(size: 10, weight: .bold, design: .monospaced)); Spacer(); Text(detail).font(.system(size: 10)).foregroundStyle(.secondary) }
    }

    private var playerPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle(th("AUDIO PLAYER"), subtitle: th("LOCAL FILE PLAYBACK"))
            NowPlayingCard(title: audio.currentFileName,
                           position: audio.currentIndex.map { "\($0 + 1) / \(audio.queue.count)" },
                           playing: audio.isPlaying)
            HStack(spacing: 10) {
                Button { openAudioPicker() } label: {
                    Label(audio.isImportingAudio ? "กำลังนำเข้า…" : "＋ เพลง", systemImage: "music.note")
                        .lineLimit(1)
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(16)
                        .background(Color(white: 0.13))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                Button { openFolderPicker() } label: {
                    Label("＋ โฟลเดอร์", systemImage: "folder")
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(16)
                        .background(Color(white: 0.13))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
            .disabled(audio.isImportingAudio)
            if !audio.importStatus.isEmpty {
                Text(audio.importStatus)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.accent)
            }
            if audio.isImportingAudio {
                ProgressView("กำลังคัดลอกและตรวจสอบไฟล์เสียง…")
                    .tint(.white)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(audio.currentFileName ?? "ยังไม่ได้เลือกไฟล์")
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(2)
                LivePlaybackBar()
                    .foregroundStyle(.secondary)
            }
            Toggle("วนเล่นซ้ำ (Loop)", isOn: $audio.loopPlayback).tint(Theme.accent)
            HStack(spacing: 12) {
                Button { audio.previousTrack() } label: {
                    Image(systemName: "backward.fill").frame(width: 44, height: 48)
                }
                .buttonStyle(PanelButtonStyle())
                .disabled(audio.queue.isEmpty)
                Button { audio.stop() } label: {
                    Image(systemName: "stop.fill").frame(width: 44, height: 48)
                }
                .buttonStyle(PanelButtonStyle())
                Button { audio.togglePlayback() } label: {
                    Label(audio.isPlaying ? "PAUSE" : "PLAY",
                          systemImage: audio.isPlaying ? "pause.fill" : "play.fill")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(PanelButtonStyle(primary: true))
                Button { audio.nextTrack() } label: {
                    Image(systemName: "forward.fill").frame(width: 44, height: 48)
                }
                .buttonStyle(PanelButtonStyle())
                .disabled(audio.queue.isEmpty)
            }
            HStack {
                Toggle("สุ่ม", isOn: $audio.shuffleEnabled).tint(Theme.accent)
                Toggle("วนทั้งคิว", isOn: $audio.repeatAllQueue).tint(Theme.accent)
            }
            .font(.system(size: 12))
            HStack {
                Toggle(th("Auto DJ"), isOn: $audio.autoDJEnabled).tint(.orange)
                Picker("เฟดข้ามเพลง", selection: $audio.crossfadeSeconds) {
                    ForEach(0...12, id: \.self) { Text($0 == 0 ? "ปิดเฟด" : "\($0) วิ").tag($0) }
                }
                .pickerStyle(.menu)
            }
            .font(.system(size: 12))
            Text("Auto DJ = สุ่ม + วนทั้งคิว + เฟดแบบ Equal Power (ไม่เฟดเมื่อเปิด Loop เพลงเดียว)")
                .font(.system(size: 10)).foregroundStyle(.secondary)
            queueList
            HStack(spacing: 10) {
                Button("★ จำโทน") { audio.saveToneForCurrentTrack() }
                Button("เรียกโทน") { audio.recallToneForCurrentTrack() }
                    .disabled(!audio.hasSavedTone)
                Toggle("เรียกอัตโนมัติ", isOn: $audio.autoRecallTone).tint(Theme.accent).fixedSize()
            }
            .font(.system(size: 11, weight: .bold))
            .tint(Theme.accent)
            Text("รองรับไฟล์ที่ AVFoundation ของ iOS สามารถถอดรหัสได้ รูปแบบที่เลือกได้อาจยังเปิดไม่ได้หากไม่มี codec ในระบบ")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .panel()
    }

    private var queueList: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("QUEUE · \(audio.queue.count) เพลง")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("ล้างคิว") { audio.clearQueue() }
                    .font(.system(size: 10, weight: .bold))
                    .tint(.red)
                    .disabled(audio.queue.isEmpty)
            }
            if audio.queue.isEmpty {
                Text("กด ＋ เพลง หรือ ＋ โฟลเดอร์ เพื่อเพิ่มเพลงเข้าคิว")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(Array(audio.queue.enumerated()), id: \.element.id) { index, item in
                            HStack(spacing: 8) {
                                Button { audio.playQueueItem(at: index) } label: {
                                    HStack {
                                        Image(systemName: audio.currentIndex == index ? "speaker.wave.2.fill" : "music.note")
                                            .foregroundStyle(audio.currentIndex == index ? Theme.accent : Color.gray)
                                            .frame(width: 18)
                                        Text(item.name).font(.system(size: 12)).lineLimit(1)
                                        Spacer()
                                    }
                                }
                                .buttonStyle(.plain)
                                Button { audio.removeQueueItem(at: index) } label: {
                                    Image(systemName: "xmark.circle").foregroundStyle(Color.gray)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(8)
                            .background(Color(white: 0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .frame(maxHeight: 240)
            }
        }
    }

    private var equalizerPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                sectionTitle(th("GRAPHIC EQ"), subtitle: th("31 BAND • INDEPENDENT L/R DSP"))
                Spacer()
                Toggle("EQ", isOn: $audio.isEQEnabled).labelsHidden().tint(Theme.accent)
            }
            HStack(spacing: 10) {
                Menu {
                    ForEach(FactoryPresets.names, id: \.self) { name in
                        Button((strongFactory && FactoryPresets.hasStrongVariant(name) ? "◆ " : "") + name) {
                            audio.applyFactoryPreset(name, strong: strongFactory)
                        }
                    }
                } label: { Label("TDK • 100 พรีเซ็ต", systemImage: "list.bullet") }
                Toggle("◆ แรง", isOn: $strongFactory).tint(.orange).fixedSize()
                Spacer()
            }
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            HStack(spacing: 10) {
                Button { audio.undoEQ() } label: { Label(th("UNDO"), systemImage: "arrow.uturn.backward") }
                    .disabled(!audio.canUndoEQ)
                Button { audio.redoEQ() } label: { Label(th("REDO"), systemImage: "arrow.uturn.forward") }
                    .disabled(!audio.canRedoEQ)
                Spacer()
                Text(th("EQ HISTORY · 50 STEPS"))
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .tint(Theme.accent)
            HStack(spacing: 12) {
                Toggle(th("LINK L/R"), isOn: $audio.eqLinked).tint(Theme.accent)
                Picker("Edit channel", selection: $audio.eqEditsRight) {
                    Text("L").tag(false)
                    Text("R").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 90)
                .disabled(audio.eqLinked)
            }
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            Picker("Band count", selection: $audio.selectedBandCount) {
                Text(th("10 BAND")).tag(10)
                Text(th("31 BAND")).tag(31)
            }
            .pickerStyle(.segmented)
            EQConsoleView(editingRight: editingRightChannel)
            Divider().overlay(Color.gray.opacity(0.3))
            HStack {
                Text(th("MASTER GAIN"))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                Spacer()
                Text(String(format: "%+.1f dB", audio.masterGain))
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.accent)
            }
            ResetSlider(value: $audio.masterGain, range: -12...12, defaultValue: 0)
            HStack {
                Button(th("FLAT")) { audio.resetEQ() }
                Spacer()
                Button(th("SAVE PRESET")) { showingPresetName = true }
            }
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            .tint(Theme.accent)
            Divider().overlay(.gray.opacity(0.3))
            Text(th("QUICK MIX PRESETS")).font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(["Bass Tight", "Vocal Clear", "Comfort", "Bass -6"], id: \.self) { name in
                    Button(name) { audio.applyQuickMixPreset(name) }.buttonStyle(PanelButtonStyle())
                }
            }
        }
        .panel()
    }

    private var presetsPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(th("PRESET LIBRARY"), subtitle: th("LOCAL FULL-DSP PRESETS • JSON IMPORT / EXPORT"))
            HStack {
                ShareLink(item: audio.exportPresetsJSON()) {
                    Label("ส่งออกคลัง", systemImage: "square.and.arrow.up").font(.system(size: 11, weight: .bold))
                }.tint(Theme.accent)
                Spacer()
                Button("ลบที่เลือก") {
                    if let selectedPreset { audio.deletePreset(named: selectedPreset); self.selectedPreset = nil }
                }.disabled(selectedPreset == nil).tint(.red)
            }
            TextEditor(text: $presetImportText)
                .frame(minHeight: 72, maxHeight: 120)
                .scrollContentBackground(.hidden)
                .background(Color.black.opacity(0.25))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.1)))
            Button("นำเข้า JSON / รหัสแชร์") {
                if presetImportText.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(PresetSharing.prefix) {
                    audio.importSharedPreset(code: presetImportText)
                } else {
                    audio.importPresetsJSON(presetImportText)
                }
                presetImportText = ""
            }
            .buttonStyle(PanelButtonStyle(primary: true))
            HStack(spacing: 12) {
                Button { showingScanner = true } label: { Label("สแกน QR", systemImage: "qrcode.viewfinder") }
                Button("สำรองตอนนี้") { audio.saveBackup() }
                Button("คืนค่าล่าสุด") { audio.restoreBackup() }
            }
            .font(.system(size: 11, weight: .bold))
            .tint(Theme.accent)
            if audio.presetLibrary.isEmpty {
                Text("ยังไม่มีพรีเซ็ตที่บันทึกไว้ ไปที่ EQ แล้วกด SAVE PRESET")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            } else {
                ForEach(audio.presetLibrary) { preset in
                    VStack(alignment: .leading, spacing: 4) {
                    Button {
                        audio.loadPreset(preset)
                        selectedPreset = preset.name
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(preset.name).font(.system(size: 14, weight: .semibold))
                                Text("MASTER \(preset.masterGain, specifier: "%+.1f") dB")
                                    .font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if selectedPreset == preset.name {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                            } else {
                                Image(systemName: "arrow.down.circle").foregroundStyle(.secondary)
                            }
                        }
                        .padding(12)
                        .background(Color(white: 0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                    HStack(spacing: 14) {
                        ShareLink(item: PresetSharing.code(for: preset) ?? "") {
                            Label("แชร์รหัส", systemImage: "square.and.arrow.up")
                        }
                        Button { qrPreset = preset } label: { Label("QR", systemImage: "qrcode") }
                    }
                    .font(.system(size: 10, weight: .bold))
                    .tint(Theme.accent)
                    .padding(.leading, 6)
                    }
                }
            }
        }
        .panel()
        .sheet(isPresented: $showingScanner) {
            ZStack(alignment: .topTrailing) {
                QRScannerView { code in
                    showingScanner = false
                    audio.importSharedPreset(code: code)
                }
                .ignoresSafeArea()
                Button("ปิด") { showingScanner = false }
                    .padding(10)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .padding()
            }
        }
        .sheet(item: $qrPreset) { preset in QRPresetSheet(preset: preset) }
    }

    private var infoPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(th("NATIVE MODULE STATUS"), subtitle: th("NO WEBVIEW"))
            statusRow(th("Native audio playback"), true, "AVAudioEngine + AVAudioPlayerNode")
            statusRow(th("31-band graphic EQ"), true, "Custom stereo DSP unit — 10 / 31 visible bands")
            statusRow(th("Master gain"), true, "Ramped output gain in the DSP unit")
            statusRow(th("DSP ON/OFF"), true, "Bypass tone-shaping stages; Dynamics remains active")
            statusRow(th("Queue / folder import"), true, "Multi-select, folder scan, next/prev, shuffle, repeat all; lock-screen controls")
            statusRow(th("Auto DJ crossfade"), true, "Two decks, equal-power overlap 1–12 s; shuffle + repeat all")
            statusRow(th("Stereo DSP node"), audio.dspAvailable, audio.dspAvailable ? "Custom AUAudioUnit is in the audio graph" : "Not created: EQ/Crossover are bypassed")
            statusRow("EQ SOLO / MUTE monitor (ฟังเฉพาะ / ปิดความถี่)", true, "Per-band band-pass solo and cascaded notch mute; listening only, not saved")
            statusRow("LED spectrum + frequency markers (สเปกตรัม LED)", true, "EQ, PARAM, XOVER, SIGNAL, STEREO, RTA, PRE/POST")
            statusRow(th("Safe auto trim"), true, "Lowers Trim when output peak nears 0 dBFS; recovers slowly")
            statusRow(th("Loop playback"), true, "Local player repeat mode")
            statusRow(th("TDK 100 factory presets"), true, "Ported curves, optional ◆ stronger variants; Listen Stereo/Mono/Side/L/R; per-track tone memory")
            statusRow(th("Quick Mix presets"), true, "Bass Tight / Vocal Clear / Comfort / Bass -6")
            statusRow(th("Smart EQ 6-second analysis"), true, "Averages 60 spectrum frames before applying correction")
            statusRow(th("RTA Peak Hold"), true, "Peak retention and manual clear")
            statusRow(th("MIC analysis modes"), true, "Stereo / Mono / Side / Left / Right spectrum selection")
            statusRow(th("Reference Match"), true, "6-second averaged reference and source analysis; correction capped ±4 dB")
            statusRow(th("Local preset storage"), true, "UserDefaults JSON")
            statusRow(th("Output RMS / Peak"), true, "Live main-mixer audio tap")
            statusRow(th("RTA / PRE / POST FFT 8192"), true, "Accelerate radix-2 FFT; 64 display bands")
            statusRow(th("PARAM P1–P4 (independent L/R)"), true, "4 peaking filters per channel in the DSP unit; LINK / EDIT L-R")
            statusRow(th("HPF / LPF (LR4) / Dynamics"), true, "LR4 filters in the DSP unit; AVAudioUnit dynamics processor")
            statusRow(th("SIGNAL"), true, "Sine + Pink Noise AVAudioSourceNode")
            statusRow(th("MIC LAB"), true, "Mic RMS, 31-point spectrum, reference match")
            statusRow(th("SCENE A/B"), true, "Persistent DSP state in UserDefaults")
            statusRow(th("Independent L/R graphic EQ"), true, "LINK / EDIT L-R / COPY; not yet tested on device")
            statusRow(th("6 OUT / multichannel routing"), false, "Requires verified multichannel route and channel mapping")
            statusRow(th("QR / share-code presets"), true, "QR generate + camera scan + EQPRO1 code; backup/restore of last state")
            statusRow(th("Cloud preset library"), false, "Needs a server; not available in this build")
            statusRow(th("External app / system-wide EQ"), false, "Not permitted by iOS app sandbox")
            statusRow(th("MIC live monitor output"), false, "Not enabled to avoid acoustic feedback without a safe monitor path")
            Text("แอปประมวลผลเฉพาะเสียงที่เล่นภายใน EQ Pro ไม่สามารถปรับเสียงของแอปอื่นทั่วทั้ง iOS ได้")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
                .padding(.top, 8)
            diagnosticsSection
        }
        .panel()
    }

    private var diagnosticsSection: some View {
        let report: String = audio.diagnosticsReport()
        return VStack(alignment: .leading, spacing: 8) {
            Divider().padding(.vertical, 6)
            Text(th("DIAGNOSTICS"))
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(Theme.accent)
            Text("ถ้าแอปมีปัญหา กดคัดลอกแล้วส่งข้อความนี้มา")
                .font(.system(size: 10)).foregroundStyle(.secondary)
            Text(report)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Color.gray)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 12) {
                Button("คัดลอก") { UIPasteboard.general.string = report }
                ShareLink(item: report) { Label("แชร์", systemImage: "square.and.arrow.up") }
                Button("ล้าง log") { audio.clearEventLog() }
            }
            .font(.system(size: 11, weight: .bold))
            .tint(Theme.accent)
        }
    }

    private func sectionTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 15, weight: .black, design: .rounded))
            Text(subtitle).font(.system(size: 9, weight: .medium, design: .monospaced)).foregroundStyle(.gray)
        }
    }

    private func statusRow(_ name: String, _ done: Bool, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(done ? Theme.accent : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 12, weight: .semibold))
                Text(detail).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Spacer()
            Text(done ? "READY IN SOURCE" : "PLANNED")
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(done ? Theme.accent : .orange)
        }
    }

    private func freqLabel(_ frequency: Float) -> String {
        frequency >= 1000 ? "\(Int(frequency / 1000))k" : "\(Int(frequency))"
    }
}

struct PanelButtonStyle: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .bold, design: .monospaced))
            .foregroundStyle(primary ? Color.black : Theme.accent)
            .background(primary ? Theme.accent : Color(white: 0.14))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

private extension View {
    func panel() -> some View {
        self.padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [Color(white: 0.095), Color(white: 0.06)], startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(LinearGradient(colors: [Color.white.opacity(0.14), Color.white.opacity(0.03)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

private struct QRPresetSheet: View {
    let preset: EQPreset

    var body: some View {
        VStack(spacing: 16) {
            Text(preset.name).font(.headline)
            if let code = PresetSharing.code(for: preset), let image = PresetSharing.qrImage(for: code) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 320)
                    .padding(12)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                Text("ให้เครื่องอื่นสแกนที่แท็บ SAVED → สแกน QR")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            } else {
                Text("ข้อมูลพรีเซ็ตใหญ่เกินกว่าจะใส่ใน QR ได้ ใช้ \"แชร์รหัส\" แทน")
                    .font(.system(size: 12)).foregroundStyle(.orange)
            }
        }
        .padding()
        .presentationDetents([.medium, .large])
    }
}

