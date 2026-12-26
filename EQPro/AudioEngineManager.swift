import Foundation
import AVFoundation
import SwiftUI
import Accelerate
import AudioToolbox
import MediaPlayer

@MainActor
final class AudioEngineManager: ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var currentFileName: String?
    @Published private(set) var duration: TimeInterval = 0
    private(set) var currentTime: TimeInterval { get { meters.currentTime } set { meters.currentTime = newValue } }
    @Published var errorMessage: String? {
        didSet { if let message = errorMessage { logEvent("ERROR: " + message) } }
    }
    /// Newest last. Kept short; shown in the INFO tab and included in the diagnostics report.
    @Published private(set) var eventLog: [String] = []
    /// Fast-changing meter values (12 Hz). Kept out of this object so the whole UI does not redraw on every tick.
    let meters = MeterHub()
    @Published private(set) var isImportingAudio = false
    @Published var masterGain: Double = 0 {
        didSet { updateMasterGain() }
    }
    @Published var isEQEnabled = true {
        didSet { updateEQState() }
    }
    // DSP switch bypasses tone-shaping stages while Dynamics remains active, matching the source app.
    @Published var dspEnabled = true { didSet { updateDSPState() } }
    @Published var loopPlayback = false
    @Published private(set) var queue: [QueueItem] = []
    @Published private(set) var currentIndex: Int?
    @Published var shuffleEnabled = false
    @Published private(set) var importStatus = ""
    /// True while the custom DSP node is part of the running graph.
    private(set) var dspInGraph = false
    var dspAvailable: Bool { dspInGraph }
    /// 0 = off. Overlaps the end of a track with the start of the next (equal-power).
    @Published var crossfadeSeconds = 0
    @Published var autoDJEnabled = false {
        didSet {
            guard autoDJEnabled != oldValue else { return }
            if autoDJEnabled {
                priorQueueMode = (shuffleEnabled, repeatAllQueue, crossfadeSeconds)
                shuffleEnabled = true
                repeatAllQueue = true
                if crossfadeSeconds == 0 { crossfadeSeconds = 6 }
            } else if let prior = priorQueueMode {
                shuffleEnabled = prior.shuffle
                repeatAllQueue = prior.repeatAll
                crossfadeSeconds = prior.seconds
                priorQueueMode = nil
            }
        }
    }
    @Published var listenMode: ListenMode = .stereo { didSet { pushListen() } }
    /// Left / Right listening: off = only that speaker plays, on = the chosen channel is sent to both speakers.
    @Published var listenMirror = false { didSet { pushListen() } }
    let meterConfig = MeterConfig()
    /// Meter updates per second: 8 saver, 15 normal, 24 smooth.
    @Published var meterRateHz: Int = {
        let saved = UserDefaults.standard.integer(forKey: "eqpro.meterRateHz")
        return saved == 0 ? 15 : saved
    }() {
        didSet {
            UserDefaults.standard.set(meterRateHz, forKey: "eqpro.meterRateHz")
            meterConfig.rateHz = Double(meterRateHz)
        }
    }
    /// Delays the meters/spectrum so they line up with sound that arrives late (Bluetooth speakers).
    @Published var visualDelayMs: Double = UserDefaults.standard.double(forKey: "eqpro.visualDelayMs") {
        didSet {
            UserDefaults.standard.set(visualDelayMs, forKey: "eqpro.visualDelayMs")
            meterConfig.visualDelayMs = visualDelayMs
        }
    }
    @Published var autoRecallTone = false
    @Published private(set) var toneRevision = 0
    @Published var repeatAllQueue = false
    /// Safe-mode trim: lowers Trim when the output peak gets near 0 dBFS, recovers slowly.
    @Published var autoTrimEnabled = false {
        didSet { if autoTrimEnabled { startAutoTrim() } else { stopAutoTrim() } }
    }
    @Published private(set) var autoTrimActive = false
    private var autoTrimTimer: Timer?
    private var remoteCommandsConfigured = false
    @Published var micAnalysisMode = "Stereo" { didSet { micModeState.set(micAnalysisMode) } }
    private(set) var averageSpectrum: [Double] { get { meters.averageSpectrum } set { meters.averageSpectrum = newValue } }
    @Published var streamServiceLabel = "Local File"
    @Published private(set) var smartEQProgress: Double = 0
    @Published private(set) var isSmartEQAnalyzing = false
    private(set) var peakHoldSpectrum: [Double] { get { meters.peakHoldSpectrum } set { meters.peakHoldSpectrum = newValue } }
    @Published var rtaPeakHoldEnabled = true
    @Published var rtaAverageEnabled = false
    /// LEFT channel gains (and both channels while `eqLinked` is on).
    @Published var bandGains: [Double] = Array(repeating: 0, count: 31) {
        didSet { updateBands() }
    }
    /// RIGHT channel gains. Mirrors `bandGains` while `eqLinked` is on.
    @Published var rightBandGains: [Double] = Array(repeating: 0, count: 31) {
        didSet { updateBands() }
    }
    @Published var eqLinked = true {
        didSet {
            guard eqLinked != oldValue else { return }
            lrDSP.setGraphicLinked(eqLinked)
            postedRightGains = postedLeftGains
            if eqLinked { rightBandGains = bandGains }
        }
    }
    /// Which channel the EQ sliders edit while the channels are unlinked.
    @Published var eqEditsRight = false
    @Published var polarityLeftInverted = false { didSet { updatePolarity() } }
    @Published var polarityRightInverted = false { didSet { updatePolarity() } }
    @Published private(set) var canUndoEQ = false
    @Published private(set) var canRedoEQ = false
    private var eqUndoStack: [[Double]] = []
    private var eqRedoStack: [[Double]] = []
    private var isBandEditInProgress = false
    private(set) var outputRMS: Double { get { meters.outputRMS } set { meters.outputRMS = newValue } }
    private(set) var outputPeak: Double { get { meters.outputPeak } set { meters.outputPeak = newValue } }
    @Published private(set) var outputRouteName: String = "Unknown"
    @Published private(set) var outputChannelCount: Int = 0
    @Published var hpfFrequency: Double = 20 { didSet { updateCrossover() } }
    @Published var lpfFrequency: Double = 20000 { didSet { updateCrossover() } }
    @Published var crossoverEnabled = false { didSet { updateCrossover() } }
    @Published var compressorEnabled = false { didSet { dynamics.bypass = !compressorEnabled } }
    @Published var compressorThreshold: Double = -18 { didSet { dynamics.threshold = Float(compressorThreshold) } }
    @Published var compressorHeadroom: Double = 2 { didSet { dynamics.headRoom = Float(max(0, compressorHeadroom)) } }
    @Published var paramEnabled = true { didSet { updateDSPState() } }
    /// These three arrays are the channel currently being edited (see `paramEditsRight`).
    @Published var paramFrequency: [Double] = [100, 500, 2500, 8000] { didSet { commitParamEdit() } }
    @Published var paramGain: [Double] = [0, 0, 0, 0] { didSet { commitParamEdit() } }
    @Published var paramQ: [Double] = [1, 1, 1, 1] { didSet { commitParamEdit() } }
    @Published var paramLinked = true {
        didSet {
            guard paramLinked != oldValue else { return }
            if paramLinked {
                if paramEditsRight { paramEditsRight = false }
                paramRightF = paramLeftF; paramRightG = paramLeftG; paramRightQ = paramLeftQ
            }
            lrDSP.setParametricLinked(paramLinked)
            updateParametric()
        }
    }
    @Published var paramEditsRight = false {
        didSet { if paramEditsRight != oldValue { loadParamEditView() } }
    }
    private var paramLeftF: [Double] = [100, 500, 2500, 8000]
    private var paramLeftG: [Double] = [0, 0, 0, 0]
    private var paramLeftQ: [Double] = [1, 1, 1, 1]
    private var paramRightF: [Double] = [100, 500, 2500, 8000]
    private var paramRightG: [Double] = [0, 0, 0, 0]
    private var paramRightQ: [Double] = [1, 1, 1, 1]
    private var isLoadingParamEdit = false
    @Published var trimGain: Double = 0 { didSet { updateTrim() } }
    @Published var isMuted = false { didSet { engine.mainMixerNode.outputVolume = isMuted ? 0 : 1 } }
    @Published var isMicRunning = false
    private(set) var micRMS: Double { get { meters.micRMS } set { meters.micRMS = newValue } }
    private(set) var micSpectrum: [Double] { get { meters.micSpectrum } set { meters.micSpectrum = newValue } }
    @Published private(set) var referenceSpectrum: [Double]?
    @Published private(set) var matchGains: [Double] = Array(repeating: 0, count: 31)
    @Published private(set) var matchReady = false
    @Published var matchStrength: Double = 0.6
    @Published private(set) var isCapturingReference = false
    @Published private(set) var isAnalyzingMatch = false
    @Published private(set) var micAnalysisProgress: Double = 0
    @Published var signalFrequency: Double = 1000 { didSet { signalState.set(frequency: signalFrequency, level: signalLevel) } }
    @Published var signalLevel: Double = -18 { didSet { signalState.set(frequency: signalFrequency, level: signalLevel) } }
    @Published var signalType = "Sine" { didSet { signalState.set(type: signalType) } }
    @Published var isSignalRunning = false
    private(set) var stereoCorrelation: Double { get { meters.stereoCorrelation } set { meters.stereoCorrelation = newValue } }
    private(set) var spectrum: [Double] { get { meters.spectrum } set { meters.spectrum = newValue } }
    private(set) var leftSpectrum: [Double] { get { meters.leftSpectrum } set { meters.leftSpectrum = newValue } }
    private(set) var rightSpectrum: [Double] { get { meters.rightSpectrum } set { meters.rightSpectrum = newValue } }
    private(set) var preSpectrum: [Double] { get { meters.preSpectrum } set { meters.preSpectrum = newValue } }
    @Published var streamCheckSeconds: Int = 10
    @Published private(set) var streamCheckAverage: Double = -120
    @Published private(set) var isStreamChecking = false
    @Published private(set) var presetLibrary: [EQPreset] = []
    private var streamSamples: [Double] = []
    private var streamTimer: Timer?
    private var smartEQTimer: Timer?
    private var smartEQSpectrumSamples: [[Double]] = []
    private var micAnalysisSamples: [[Double]] = []
    private var micAnalysisTimer: Timer?
    private let dynamics = DynamicsProcessorNode()
    private let micEngine = AVAudioEngine()
    private var signalNode: AVAudioSourceNode?
    private let signalState = SignalRenderState()
    private let micModeState = MicAnalysisModeState()

    // ISO-style 1/3-octave centers: a real 31-filter AVAudioUnitEQ graph.
    let frequencies: [Float] = [20, 25, 31.5, 40, 50, 63, 80, 100, 125, 160, 200, 250, 315, 400, 500, 630, 800, 1000, 1250, 1600, 2000, 2500, 3150, 4000, 5000, 6300, 8000, 10000, 12500, 16000, 20000]

    @Published var selectedBandCount: Int = 31
    var displayBandIndices: [Int] {
        selectedBandCount == 10
            ? [2, 5, 8, 11, 14, 17, 20, 23, 26, 29]
            : Array(frequencies.indices)
    }

    private let engine = AVAudioEngine()
    /// Two decks so Auto DJ can overlap tracks. `player` is always the deck that is currently audible.
    private let deckA = AVAudioPlayerNode()
    private let deckB = AVAudioPlayerNode()
    private var activeDeckIsB = false
    private var player: AVAudioPlayerNode { activeDeckIsB ? deckB : deckA }
    private var inactiveDeck: AVAudioPlayerNode { activeDeckIsB ? deckA : deckB }
    private var crossfadeTimer: Timer?
    private var fadeOutgoing: AVAudioPlayerNode?
    private var isCrossfading = false
    private var crossfadeSkipTrack: Int?
    private var priorQueueMode: (shuffle: Bool, repeatAll: Bool, seconds: Int)?
    private let signalMixer = AVAudioMixerNode()
    /// Custom stereo DSP node: L/R graphic EQ, parametric EQ and LR4 crossover (see StereoDSPUnit.swift).
    private let lrDSP = StereoDSPNode()
    private var postedLeftGains: [Double] = Array(repeating: 0, count: 31)
    private var postedRightGains: [Double] = Array(repeating: 0, count: 31)
    private var audioFile: AVAudioFile?
    private var timer: Timer?
    private var scheduledSegmentStartTime: TimeInterval = 0
    private var playbackGeneration = 0
    private var isConfigured = false
    /// Last-resort playback graph used when an iOS route rejects the custom AU/DSP format.
    private var directPlaybackFallback = false
    private var isAccessingSecurityScopedURL = false
    private var interruptionObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?
    private var configObserver: NSObjectProtocol?
    private var wasPlayingBeforeInterruption = false

    init() {
        configureSession()
        configureBands()
        presetLibrary = loadPresets()
        refreshAudioRoute()
        restoreQueue()
        configureRemoteCommands()
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(), queue: .main
        ) { [weak self] notification in
            guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .ended {
                let optionsRaw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                let shouldResume = AVAudioSession.InterruptionOptions(rawValue: optionsRaw).contains(.shouldResume)
                Task { @MainActor in self?.interruptionEnded(shouldResume: shouldResume) }
            }
            if type == .began {
                Task { @MainActor in
                    self?.wasPlayingBeforeInterruption = self?.isPlaying ?? false
                    self?.finishCrossfadeImmediately()
                    self?.updatePlaybackPositionFromRenderClock()
                    self?.player.pause()
                    self?.isPlaying = false
                    self?.stopProgressTimer()
                    self?.stopMicAnalysis()
                    self?.stopSignalGenerator()
                }
            }
        }
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(), queue: .main
        ) { [weak self] notification in
            let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            let reason = raw.flatMap { AVAudioSession.RouteChangeReason(rawValue: $0) }
            Task { @MainActor in
                self?.refreshAudioRoute()
                if reason == .oldDeviceUnavailable { self?.pauseForRouteLoss() }
            }
        }
        // The engine stops by itself when the output route or sample rate changes (Bluetooth connect/disconnect,
        // headphones, call). Without restarting it the music just goes silent.
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.handleEngineConfigurationChange() } }
    }

    private func handleEngineConfigurationChange() {
        guard isConfigured else { return }
        let wasPlaying = isPlaying
        let resumeAt = currentTime
        logEvent("engine configuration changed; running=\(engine.isRunning) playing=\(wasPlaying) at \(Int(resumeAt)) s")
        refreshAudioRoute()
        finishCrossfadeImmediately()
        playbackGeneration += 1
        stopProgressTimer()
        do {
            if !engine.isRunning { try engine.start() }
            installOutputMeter()
        } catch {
            isPlaying = false
            errorMessage = "เริ่ม engine ใหม่ไม่สำเร็จหลังเส้นทางเสียงเปลี่ยน: \(error.localizedDescription)"
            return
        }
        if wasPlaying, audioFile != nil {
            seek(to: resumeAt)
            logEvent("playback resumed after route/format change")
        } else {
            isPlaying = false
        }
    }

    /// Output device disappeared (Bluetooth off, headphones unplugged): pause instead of blasting the phone speaker.
    private func pauseForRouteLoss() {
        guard isPlaying else { return }
        togglePlayback()
        logEvent("paused: output device was removed")
    }

    private func interruptionEnded(shouldResume: Bool) {
        logEvent("interruption ended; shouldResume=\(shouldResume)")
        try? AVAudioSession.sharedInstance().setActive(true)
        if shouldResume && wasPlayingBeforeInterruption && !isPlaying {
            do {
                if !engine.isRunning { try engine.start() }
                togglePlayback()
            } catch {
                errorMessage = "เล่นต่อหลังถูกขัดจังหวะไม่สำเร็จ: \(error.localizedDescription)"
            }
        }
        wasPlayingBeforeInterruption = false
    }

    deinit {
        timer?.invalidate()
        streamTimer?.invalidate()
        smartEQTimer?.invalidate()
        micAnalysisTimer?.invalidate()
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
    }

    func refreshAudioRoute() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        outputRouteName = outputs.map(\.portName).joined(separator: ", ")
        outputChannelCount = outputs.reduce(0) { $0 + ($1.channels?.count ?? 0) }
    }

    private func configureSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            // .allowBluetooth / .allowAirPlay are only valid for playAndRecord and make setCategory fail (-50).
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        } catch {
            errorMessage = "ตั้งค่า Audio Session ไม่สำเร็จ: \(error.localizedDescription)"
        }
    }

    private func configureBands() {
        updateBands()
        updateParametric()
        updateCrossover()
        updateDSPState()
        updateTrim()
    }

    func startSignalGenerator() {
        do {
            if !isConfigured { try configureGraph() }
            if !engine.isRunning { try engine.start() }
            signalState.set(enabled: true)
            isSignalRunning = true
        } catch { errorMessage = "Signal Generator เริ่มไม่สำเร็จ: \(error.localizedDescription)" }
    }

    func stopSignalGenerator() {
        signalState.set(enabled: false)
        isSignalRunning = false
    }

    private func configureDSPNodes() {
        updateParametric()
        updateCrossover()
        dynamics.bypass = true
        dynamics.threshold = Float(compressorThreshold)
        dynamics.headRoom = Float(compressorHeadroom)
    }

    private func commitParamEdit() {
        guard !isLoadingParamEdit else { return }
        if paramEditsRight && !paramLinked {
            paramRightF = paramFrequency; paramRightG = paramGain; paramRightQ = paramQ
        } else {
            paramLeftF = paramFrequency; paramLeftG = paramGain; paramLeftQ = paramQ
            if paramLinked { paramRightF = paramFrequency; paramRightG = paramGain; paramRightQ = paramQ }
        }
        updateParametric()
    }

    private func loadParamEditView() {
        isLoadingParamEdit = true
        if paramEditsRight && !paramLinked {
            paramFrequency = paramRightF; paramGain = paramRightG; paramQ = paramRightQ
        } else {
            paramFrequency = paramLeftF; paramGain = paramLeftG; paramQ = paramLeftQ
        }
        isLoadingParamEdit = false
    }

    private func updateParametric() {
        func post(_ f: [Double], _ g: [Double], _ q: [Double], right: Bool) {
            guard f.count == 4, g.count == 4, q.count == 4 else { return }
            for i in 0..<4 {
                lrDSP.setParametric(band: i,
                                    frequency: max(20, min(20000, f[i])),
                                    gain: max(-12, min(12, g[i])),
                                    q: max(0.1, min(5.0, q[i])),
                                    right: right)
            }
        }
        post(paramLeftF, paramLeftG, paramLeftQ, right: false)
        if !paramLinked { post(paramRightF, paramRightG, paramRightQ, right: true) }
    }

    private func applyParamScene(_ scene: EQScene) {
        paramLinked = scene.paramLinked ?? true
        if paramEditsRight { paramEditsRight = false }
        paramLeftF = scene.paramFrequency; paramLeftG = scene.paramGain; paramLeftQ = scene.paramQ
        if let f = scene.paramRightFrequency, let g = scene.paramRightGain, let q = scene.paramRightQ,
           f.count == 4, g.count == 4, q.count == 4 {
            paramRightF = f; paramRightG = g; paramRightQ = q
        } else {
            paramRightF = paramLeftF; paramRightG = paramLeftG; paramRightQ = paramLeftQ
        }
        if paramLinked { paramRightF = paramLeftF; paramRightG = paramLeftG; paramRightQ = paramLeftQ }
        loadParamEditView()
        updateParametric()
    }

    private func updateCrossover() {
        lrDSP.setCrossover(hpf: max(20, min(20000, hpfFrequency)),
                           lpf: max(20, min(20000, lpfFrequency)),
                           enabled: dspEnabled && crossoverEnabled)
    }

    private func updatePolarity() {
        lrDSP.setPolarity(left: polarityLeftInverted, right: polarityRightInverted)
    }

    private func updateTrim() {
        lrDSP.setOutputGain(db: masterGain + trimGain)
    }

    private func installOutputMeter() {
        meterConfig.rateHz = Double(meterRateHz)
        meterConfig.visualDelayMs = visualDelayMs
        let mixer = engine.mainMixerNode
        mixer.removeTap(onBus: 0)
        for node in [signalMixer as AVAudioNode, lrDSP.node] where engine.attachedNodes.contains(where: { $0 === node }) {
            node.removeTap(onBus: 0)
        }

        // PRE = signal before the EQ/DSP chain (taken at the player mixer), POST = final output.
        // In the direct-playback fallback there is no DSP, so PRE would equal POST and is not drawn.
        if dspInGraph && !directPlaybackFallback {
            let preState = MeterTapState()
            let demand = meters.demand
            let config = meterConfig
            signalMixer.installTap(onBus: 0, bufferSize: 2048, format: nil) { [weak self, preState, demand, config] buffer, _ in
                let want = demand.snapshot()
                guard want.active, want.pre, let channel = buffer.floatChannelData else { return }
                let frames = Int(buffer.frameLength)
                let channels = Int(buffer.format.channelCount)
                guard frames > 0, channels > 0 else { return }
                preState.left.append(channel[0], count: frames)
                preState.right.append(channel[min(1, channels - 1)], count: frames)
                preState.throttle.setRate(config.rateHz)
                guard preState.throttle.shouldProcess() else { return }
                let rate = buffer.format.sampleRate
                let leftBins = preState.left.withSamples { Self.makeSpectrum($0, count: RollingWindow.size, sampleRate: rate) }
                let rightBins = preState.right.withSamples { Self.makeSpectrum($0, count: RollingWindow.size, sampleRate: rate) }
                var mean: [Double] = []
                mean.reserveCapacity(leftBins.count)
                for (l, r) in zip(leftBins, rightBins) { mean.append((l + r) * 0.5) }
                var frame = MeterFrame(sampleRate: rate)
                frame.pre = mean
                let delay = config.visualDelayMs
                let sendFrame = frame
                Task { @MainActor in
                    if delay > 1 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000)) }
                    self?.publish(sendFrame)
                }
            }
        }

        let postState = MeterTapState()
        let demand = meters.demand
        let config = meterConfig
        mixer.installTap(onBus: 0, bufferSize: 2048, format: nil) { [weak self, postState, demand, config] buffer, _ in
            let want = demand.snapshot()
            guard want.active, let channel = buffer.floatChannelData else { return }
            let frames = Int(buffer.frameLength)
            let channels = Int(buffer.format.channelCount)
            guard frames > 0, channels > 0 else { return }

            var bufferPeak: Float = 0
            for c in 0..<channels {
                for i in 0..<frames { bufferPeak = max(bufferPeak, abs(channel[c][i])) }
            }
            postState.notePeak(bufferPeak)
            if want.post {
                postState.left.append(channel[0], count: frames)
                postState.right.append(channel[min(1, channels - 1)], count: frames)
            }
            postState.throttle.setRate(config.rateHz)
            guard postState.throttle.shouldProcess() else { return }

            var sum: Double = 0
            var cross = 0.0, leftEnergy = 0.0, rightEnergy = 0.0
            for c in 0..<channels {
                for i in 0..<frames {
                    let v = Double(channel[c][i])
                    sum += v * v
                }
            }
            if channels >= 2 {
                for i in 0..<frames {
                    let l = Double(channel[0][i]), r = Double(channel[1][i])
                    cross += l * r; leftEnergy += l * l; rightEnergy += r * r
                }
            }
            let rate = buffer.format.sampleRate
            var frame = MeterFrame(sampleRate: rate)
            frame.rms = 20 * log10(max(1e-6, sqrt(sum / Double(frames * channels))))
            frame.peak = 20 * log10(max(1e-6, Double(postState.takePeak())))
            frame.correlation = channels >= 2 ? cross / sqrt(max(1e-12, leftEnergy * rightEnergy)) : 1.0
            if want.post {
                let leftBins = postState.left.withSamples { Self.makeSpectrum($0, count: RollingWindow.size, sampleRate: rate) }
                let rightBins = channels >= 2
                    ? postState.right.withSamples { Self.makeSpectrum($0, count: RollingWindow.size, sampleRate: rate) }
                    : leftBins
                // A mono route is mirrored for display only; it is not represented as true stereo.
                var mean: [Double] = []
                mean.reserveCapacity(leftBins.count)
                for (l, r) in zip(leftBins, rightBins) { mean.append((l + r) * 0.5) }
                frame.bins = mean
                frame.left = leftBins
                frame.right = rightBins
            }
            let delay = config.visualDelayMs
            let sendFrame = frame
            Task { @MainActor in
                if delay > 1 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000)) }
                self?.publish(sendFrame)
            }
        }
    }

    /// Applies one meter update. Spectrum values rise at once and fall slowly, so the LEDs stay calm.
    private func publish(_ f: MeterFrame) {
        meters.highFrequency = SpectrumAnalysis.highFrequency(sampleRate: f.sampleRate)
        let fall: Double = 45.0 / max(2.0, Double(meterRateHz))
        if let v = f.rms { outputRMS = v }
        if let v = f.peak { outputPeak = v }
        if let v = f.correlation { stereoCorrelation = max(-1.0, min(1.0, v)) }
        if let raw = f.bins {
            let bins = SpectrumAnalysis.smoothed(previous: meters.spectrum, new: raw, fall: fall)
            spectrum = bins
            if let l = f.left { leftSpectrum = SpectrumAnalysis.smoothed(previous: meters.leftSpectrum, new: l, fall: fall) }
            if let r = f.right { rightSpectrum = SpectrumAnalysis.smoothed(previous: meters.rightSpectrum, new: r, fall: fall) }
            if rtaAverageEnabled {
                let previous: [Double] = averageSpectrum
                var merged: [Double] = []
                merged.reserveCapacity(min(previous.count, bins.count))
                for (old, new) in zip(previous, bins) {
                    let smoothed: Double = old * 0.85 + new * 0.15
                    merged.append(old <= -89 ? new : smoothed)
                }
                averageSpectrum = merged
            } else {
                averageSpectrum = bins
            }
            if rtaPeakHoldEnabled {
                let held: [Double] = peakHoldSpectrum
                var peaks: [Double] = []
                peaks.reserveCapacity(min(held.count, bins.count))
                for (old, new) in zip(held, bins) { peaks.append(max(old, new)) }
                peakHoldSpectrum = peaks
            }
        }
        if let raw = f.pre {
            preSpectrum = SpectrumAnalysis.smoothed(previous: meters.preSpectrum, new: raw, fall: fall)
        }
    }

    nonisolated private static func makeSpectrum(_ samples: UnsafePointer<Float>, count: Int, sampleRate: Double) -> [Double] {
        // Real 8192-point radix-2 FFT, reduced to 64 logarithmic display bands. Each band sums the power of
        // the FFT bins inside it (like a real-time analyzer), so a tone shows its true level and pink noise is flat.
        let nFFT = 8192
        let log2n = vDSP_Length(13)
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else {
            return Array(repeating: -90, count: 64)
        }
        defer { vDSP_destroy_fftsetup(setup) }

        var time = [Float](repeating: 0, count: nFFT)
        let copied = min(count, nFFT)
        if copied > 0 {
            for i in 0..<copied {
                let sourceIndex = count - copied + i
                let phase: Double = 2.0 * Double.pi * Double(i) / Double(nFFT - 1)
                let window: Double = 0.5 - 0.5 * cos(phase)
                time[nFFT - copied + i] = samples[sourceIndex] * Float(window)
            }
        }

        var real = [Float](repeating: 0, count: nFFT / 2)
        var imag = [Float](repeating: 0, count: nFFT / 2)
        var magnitudes = [Float](repeating: 0, count: nFFT / 2)
        for i in 0..<(nFFT / 2) {
            real[i] = time[i * 2]
            imag[i] = time[i * 2 + 1]
        }
        real.withUnsafeMutableBufferPointer { realBuffer in
            imag.withUnsafeMutableBufferPointer { imagBuffer in
                var split = DSPSplitComplex(realp: realBuffer.baseAddress!, imagp: imagBuffer.baseAddress!)
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                magnitudes.withUnsafeMutableBufferPointer { magnitudeBuffer in
                    vDSP_zvmags(&split, 1, magnitudeBuffer.baseAddress!, 1, vDSP_Length(nFFT / 2))
                }
            }
        }

        let top: Double = SpectrumAnalysis.highFrequency(sampleRate: sampleRate)
        let low: Double = log(SpectrumAnalysis.lowFrequency)
        let high: Double = log(top)
        let halfStep: Double = exp((high - low) / 63.0 / 2.0)
        let binsPerHz: Double = Double(nFFT) / sampleRate
        var result = Array(repeating: -90.0, count: 64)
        for band in 0..<64 {
            let center: Double = exp(low + (high - low) * Double(band) / 63.0)
            let lowBin: Int = max(1, min(nFFT / 2 - 1, Int(center / halfStep * binsPerHz)))
            let highBin: Int = max(lowBin, min(nFFT / 2 - 1, Int(center * halfStep * binsPerHz)))
            var power: Double = 0
            for bin in lowBin...highBin { power += Double(magnitudes[bin]) }
            let magnitude: Double = sqrt(power) / Double(nFFT)
            result[band] = max(-90, 20 * log10(max(1e-6, magnitude)))
        }
        return result
    }

    func startMicAnalysis() {
        guard !isMicRunning else { return }
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            Task { @MainActor in
                guard let self else { return }
                guard granted else { self.errorMessage = "ต้องอนุญาตไมโครโฟนเพื่อใช้ MIC LAB"; return }
                do {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetooth])
                    try session.setActive(true)
                    let input = self.micEngine.inputNode
                    let format = input.outputFormat(forBus: 0)
                    let modeState = self.micModeState
                    input.installTap(onBus: 0, bufferSize: 8192, format: format) { [weak self] buffer, _ in
                        guard let channels = buffer.floatChannelData else { return }
                        let n = Int(buffer.frameLength)
                        guard n > 0 else { return }
                        let channelCount = Int(buffer.format.channelCount)
                        let mode = modeState.snapshot()
                        var selected = [Float](repeating: 0, count: n)
                        for i in 0..<n {
                            let left = channels[0][i]
                            let right = channelCount > 1 ? channels[1][i] : left
                            switch mode {
                            case "Left": selected[i] = left
                            case "Right": selected[i] = right
                            case "Mono": selected[i] = (left + right) * 0.5
                            case "Side": selected[i] = (left - right) * 0.5
                            default: selected[i] = (left + right) * 0.5
                            }
                        }
                        var sum = 0.0
                        for sample in selected { sum += Double(sample * sample) }
                        let db = 20 * log10(max(1e-6, sqrt(sum / Double(n))))
                        let full = selected.withUnsafeBufferPointer { Self.makeSpectrum($0.baseAddress!, count: n, sampleRate: format.sampleRate) }
                        let reduced = (0..<31).map { full[min(63, $0 * 2)] }
                        Task { @MainActor in
                            guard let self else { return }
                            self.micRMS = db
                            self.micSpectrum = reduced
                            if self.isCapturingReference || self.isAnalyzingMatch {
                                self.micAnalysisSamples.append(reduced)
                            }
                        }
                    }
                    try self.micEngine.start()
                    self.isMicRunning = true
                } catch { self.errorMessage = "เปิด MIC LAB ไม่สำเร็จ: \(error.localizedDescription)" }
            }
        }
    }

    func stopMicAnalysis() {
        if micEngine.isRunning { micEngine.inputNode.removeTap(onBus: 0); micEngine.stop() }
        isMicRunning = false
        micAnalysisTimer?.invalidate()
        micAnalysisTimer = nil
        isCapturingReference = false
        isAnalyzingMatch = false
        micAnalysisSamples.removeAll()
        micRMS = -120
        micSpectrum = Array(repeating: -90, count: 31)
        do { try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default) } catch { }
    }

    func smartEQFromOutput() {
        guard !isSmartEQAnalyzing else { return }
        smartEQSpectrumSamples.removeAll(keepingCapacity: true)
        smartEQProgress = 0
        isSmartEQAnalyzing = true
        smartEQTimer?.invalidate()
        var elapsed = 0
        smartEQTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self else { timer.invalidate(); return }
                self.smartEQSpectrumSamples.append(self.spectrum)
                elapsed += 1
                self.smartEQProgress = min(1, Double(elapsed) / 60.0)
                guard elapsed >= 60 else { return }
                timer.invalidate()
                self.smartEQTimer = nil
                self.isSmartEQAnalyzing = false
                let sampleCount = Double(self.smartEQSpectrumSamples.count)
                guard sampleCount > 0 else { self.errorMessage = "ไม่มีสัญญาณสำหรับวิเคราะห์ Smart EQ"; return }
                let averaged = (0..<64).map { bin in
                    self.smartEQSpectrumSamples.reduce(0.0) { $0 + $1[bin] } / sampleCount
                }
                let active = averaged.filter { $0 > -85 }
                guard active.count >= 8 else { self.errorMessage = "ระดับเสียงต่ำเกินไปสำหรับ Smart EQ"; return }
                let target = active.reduce(0, +) / Double(active.count)
                let corrections = (0..<31).map { index -> Double in
                    let bin = min(63, Int(Double(index) * 63.0 / 30.0))
                    return max(-4, min(4, (target - averaged[bin]) * 0.25))
                }
                self.recordEQUndo()
                self.bandGains = zip(self.bandGains, corrections).map { max(-12, min(12, $0 + $1)) }
                self.smartEQSpectrumSamples.removeAll()
            }
        }
    }

    func clearPeakHold() {
        peakHoldSpectrum = Array(repeating: -90, count: 64)
        averageSpectrum = Array(repeating: -90, count: 64)
    }

    func applyQuickMixPreset(_ name: String) {
        recordEQUndo()
        let values: [Double]
        switch name {
        case "Bass Tight": values = [-1,-1,0,1,2,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
        case "Vocal Clear": values = [0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,2,3,3,2,1,0,0,0,0,0,0,0,0,0,0,0]
        case "Comfort": values = [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,-1,-1,-1,-1,-1,0,0,0,0,0]
        case "Bass -6": values = [-6,-6,-5,-4,-3,-2,-1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
        default: values = Array(repeating: 0, count: 31)
        }
        bandGains = values
    }

    private func updateDSPState() {
        lrDSP.setGraphicBypassed(!dspEnabled || !isEQEnabled)
        lrDSP.setParametricBypassed(!dspEnabled || !paramEnabled)
        updateCrossover()
        // Dynamics intentionally remains active when DSP tone-shaping is switched off.
    }

    func captureReferenceTone() {
        guard isMicRunning else { errorMessage = "กรุณาเปิดไมโครโฟนก่อนเก็บ Reference"; return }
        micAnalysisTimer?.invalidate()
        micAnalysisSamples.removeAll()
        micAnalysisProgress = 0
        isCapturingReference = true
        isAnalyzingMatch = false
        matchReady = false
        runMicAnalysisWindow { [weak self] samples in
            guard let self else { return }
            guard !samples.isEmpty else {
                self.errorMessage = "ไม่มีข้อมูลไมโครโฟนในช่วงเก็บ Reference"
                self.isCapturingReference = false
                return
            }
            self.referenceSpectrum = Self.averageSpectra(samples)
            self.isCapturingReference = false
        }
    }

    func analyzeReferenceMatch() {
        guard isMicRunning else { errorMessage = "กรุณาเปิดไมโครโฟนก่อนวิเคราะห์"; return }
        guard referenceSpectrum != nil else { errorMessage = "กรุณาเก็บเสียงต้นแบบก่อน"; return }
        micAnalysisTimer?.invalidate()
        micAnalysisSamples.removeAll()
        micAnalysisProgress = 0
        isCapturingReference = false
        isAnalyzingMatch = true
        matchReady = false
        runMicAnalysisWindow { [weak self] samples in
            guard let self, let reference = self.referenceSpectrum else { return }
            guard !samples.isEmpty else {
                self.errorMessage = "ไม่มีข้อมูลไมโครโฟนในช่วงวิเคราะห์ Source"
                self.isAnalyzingMatch = false
                return
            }
            let source = Self.averageSpectra(samples)
            self.matchGains = zip(reference, source).map { ref, measured in
                max(-4, min(4, (ref - measured) * 0.35 * self.matchStrength))
            }
            self.isAnalyzingMatch = false
            self.matchReady = true
        }
    }

    private func runMicAnalysisWindow(completion: @escaping @MainActor ([[Double]]) -> Void) {
        var ticks = 0
        micAnalysisTimer?.invalidate()
        micAnalysisTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self else { timer.invalidate(); return }
                ticks += 1
                self.micAnalysisProgress = min(1, Double(ticks) / 60.0)
                guard ticks >= 60 else { return }
                timer.invalidate()
                self.micAnalysisTimer = nil
                let samples = self.micAnalysisSamples
                self.micAnalysisSamples.removeAll()
                completion(samples)
            }
        }
    }

    nonisolated private static func averageSpectra(_ samples: [[Double]]) -> [Double] {
        guard !samples.isEmpty else { return Array(repeating: -90, count: 31) }
        return (0..<31).map { index in
            samples.reduce(0.0) { $0 + ($1.indices.contains(index) ? $1[index] : -90) } / Double(samples.count)
        }
    }

    func cancelMicReferenceOperation() {
        micAnalysisTimer?.invalidate()
        micAnalysisTimer = nil
        micAnalysisSamples.removeAll()
        isCapturingReference = false
        isAnalyzingMatch = false
        micAnalysisProgress = 0
    }

    func applyReferenceMatch() {
        guard matchReady else { errorMessage = "กรุณาวิเคราะห์ Reference Match ก่อน"; return }
        recordEQUndo()
        bandGains = zip(bandGains, matchGains).map { max(-12, min(12, $0 + $1)) }
        matchReady = false
    }

    func startStreamCheck() {
        streamSamples.removeAll()
        isStreamChecking = true
        streamTimer?.invalidate()
        streamTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isStreamChecking else { return }
                self.streamSamples.append(self.outputRMS)
                if self.streamSamples.count >= max(1, self.streamCheckSeconds * 10) {
                    self.streamCheckAverage = self.streamSamples.reduce(0, +) / Double(self.streamSamples.count)
                    self.isStreamChecking = false
                    self.streamTimer?.invalidate()
                }
            }
        }
    }

    func saveSceneA() { saveScene(key: "eqpro.scene.A") }
    func saveSceneB() { saveScene(key: "eqpro.scene.B") }
    func recallSceneA() { recallScene(key: "eqpro.scene.A") }
    func recallSceneB() { recallScene(key: "eqpro.scene.B") }

    private func saveScene(key: String) {
        if let data = try? JSONEncoder().encode(currentScene()) { UserDefaults.standard.set(data, forKey: key) }
    }

    private func recallScene(key: String) {
        guard let data = UserDefaults.standard.data(forKey: key),
              let scene = try? JSONDecoder().decode(EQScene.self, from: data) else {
            errorMessage = "ยังไม่มี Scene ที่บันทึกไว้"
            return
        }
        applyScene(scene)
    }

    private func currentScene() -> EQScene {
        EQScene(gains: bandGains, masterGain: masterGain, trimGain: trimGain,
                eqEnabled: isEQEnabled, paramEnabled: paramEnabled,
                paramFrequency: paramLeftF, paramGain: paramLeftG, paramQ: paramLeftQ,
                crossoverEnabled: crossoverEnabled, hpf: hpfFrequency, lpf: lpfFrequency,
                dynamicsEnabled: compressorEnabled, dynamicsThreshold: compressorThreshold,
                dynamicsHeadroom: compressorHeadroom,
                rightGains: rightBandGains, eqLinked: eqLinked,
                paramRightFrequency: paramRightF, paramRightGain: paramRightG, paramRightQ: paramRightQ,
                paramLinked: paramLinked)
    }

    private func applyScene(_ scene: EQScene) {
        eqLinked = scene.eqLinked ?? true
        if let right = scene.rightGains, right.count == frequencies.count { rightBandGains = right }
        bandGains = scene.gains; masterGain = scene.masterGain; trimGain = scene.trimGain
        isEQEnabled = scene.eqEnabled; paramEnabled = scene.paramEnabled
        applyParamScene(scene)
        crossoverEnabled = scene.crossoverEnabled; hpfFrequency = scene.hpf; lpfFrequency = scene.lpf
        compressorEnabled = scene.dynamicsEnabled; compressorThreshold = scene.dynamicsThreshold
        compressorHeadroom = scene.dynamicsHeadroom
    }

    private func configureGraph() throws {
        guard !isConfigured else { return }
        dspInGraph = lrDSP.isAvailable
        engine.attach(deckA)
        engine.attach(deckB)
        engine.attach(signalMixer)
        if lrDSP.isAvailable { engine.attach(lrDSP.node) }
        engine.attach(dynamics)
        engine.connect(deckA, to: signalMixer, fromBus: 0, toBus: 0, format: nil)
        engine.connect(deckB, to: signalMixer, fromBus: 0, toBus: 2, format: nil)
        let signalFormat = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        let renderState = signalState
        var phase = 0.0
        var randomState: UInt32 = 0x12345678
        var pink0: Float = 0, pink1: Float = 0, pink2: Float = 0
        var pink3: Float = 0, pink4: Float = 0, pink5: Float = 0
        signalNode = AVAudioSourceNode(format: signalFormat) { _, _, frameCount, audioBufferList -> OSStatus in
            let (enabled, frequency, level, type) = renderState.snapshot()
            let amplitude = Float(pow(10.0, level / 20.0))
            let increment = 2.0 * Double.pi * frequency / 44100.0
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let outputPointers = buffers.map { $0.mData?.assumingMemoryBound(to: Float.self) }
            for frame in 0..<Int(frameCount) {
                var raw: Float = 0
                if type == "Pink Noise" {
                    randomState = 1664525 &* randomState &+ 1013904223
                    let white = Float(Double(randomState) / Double(UInt32.max) * 2.0 - 1.0)
                    pink0 = 0.99886 * pink0 + white * 0.0555179
                    pink1 = 0.99332 * pink1 + white * 0.0750759
                    pink2 = 0.96900 * pink2 + white * 0.1538520
                    pink3 = 0.86650 * pink3 + white * 0.3104856
                    pink4 = 0.55000 * pink4 + white * 0.5329522
                    pink5 = -0.7616 * pink5 - white * 0.0168980
                    let pinkSum: Float = pink0 + pink1 + pink2 + pink3 + pink4 + pink5
                    let whiteTerm: Float = white * 0.5362
                    raw = (pinkSum + whiteTerm) * 0.11
                } else {
                    raw = Float(sin(phase))
                }
                let sample = enabled ? max(-0.95, min(0.95, amplitude * raw)) : 0
                for pointer in outputPointers { pointer?[frame] = sample }
                phase += increment
                if phase >= 2.0 * Double.pi { phase -= 2.0 * Double.pi }
            }
            return noErr
        }
        if let signalNode {
            engine.attach(signalNode)
            engine.connect(signalNode, to: signalMixer, fromBus: 0, toBus: 1, format: signalFormat)
        }
        // One explicit format for the whole effect chain. With `format: nil` the custom unit ended up with
        // different input and output sample rates and the engine failed with -10868 (format not supported).
        let hardwareRate: Double = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let chainRate: Double = hardwareRate >= 8000 ? hardwareRate : 48000
        let chainFormat = AVAudioFormat(standardFormatWithSampleRate: chainRate, channels: 2)!
        if dspInGraph {
            engine.connect(signalMixer, to: lrDSP.node, format: chainFormat)
            engine.connect(lrDSP.node, to: dynamics, format: chainFormat)
        } else {
            errorMessage = "โหนด DSP L/R เริ่มไม่สำเร็จ เสียงจะเล่นโดยไม่มี EQ/Crossover"
            engine.connect(signalMixer, to: dynamics, format: chainFormat)
        }
        engine.connect(dynamics, to: engine.mainMixerNode, format: chainFormat)
        configureDSPNodes()
        updateDSPState()
        installOutputMeter()
        do {
            try engine.start()
        } catch {
            // Some Bluetooth/USB routes reject the custom AU format even when the
            // DSP node reports that it is available. Rebuild a minimal native graph
            // so the selected track remains playable instead of returning -10868.
            let firstError = error
            logEvent("engine start failed: \(firstError.localizedDescription) -> rebuilding direct player graph")
            engine.stop()
            engine.reset()
            engine.mainMixerNode.removeTap(onBus: 0)
            for node in [deckA as AVAudioNode, deckB, signalMixer, dynamics, lrDSP.node] {
                if engine.attachedNodes.contains(where: { $0 === node }) { engine.detach(node) }
            }
            if let signalNode, engine.attachedNodes.contains(where: { $0 === signalNode }) {
                engine.detach(signalNode)
            }
            engine.attach(deckA)
            engine.attach(deckB)
            engine.connect(deckA, to: engine.mainMixerNode, format: nil)
            engine.connect(deckB, to: engine.mainMixerNode, format: nil)
            directPlaybackFallback = true
            dspInGraph = false
            installOutputMeter()
            do {
                try engine.start()
                errorMessage = "อุปกรณ์เสียงไม่รองรับเส้นทาง DSP นี้ จึงเปิดเล่นด้วยโหมดความเข้ากันได้ (ปิด EQ/DSP ชั่วคราว)"
                logEvent("direct playback fallback started")
            } catch {
                isConfigured = false
                logEvent("direct playback fallback failed: \(error.localizedDescription)")
                throw error
            }
        }
        isConfigured = true
        logEvent("engine started at \(Int(chainRate)) Hz, DSP node \(dspInGraph ? "ok" : "BYPASSED")")
    }

    // MARK: - Import and queue

    func importAudio(from sourceURL: URL) { importAudios(from: [sourceURL]) }

    /// Scans a chosen folder (including subfolders) for audio files and imports them in name order.
    func importFolder(_ folder: URL) {
        let didStart = folder.startAccessingSecurityScopedResource()
        let extensions: Set<String> = ["mp3", "m4a", "aac", "wav", "wave", "aif", "aiff", "aifc", "caf", "flac", "alac", "mp4"]
        var found: [URL] = []
        if let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let url as URL in enumerator where extensions.contains(url.pathExtension.lowercased()) {
                found.append(url)
                if found.count >= 300 { break }
            }
        }
        found.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        guard !found.isEmpty else {
            if didStart { folder.stopAccessingSecurityScopedResource() }
            errorMessage = "ไม่พบไฟล์เสียงในโฟลเดอร์นี้"
            return
        }
        importAudios(from: found, extraScopes: didStart ? [folder] : [])
    }

    /// Copies each file into the app sandbox off the main actor, validates it, then adds it to the queue.
    /// Files that fail are removed again; the loaded track is only replaced when nothing is playing.
    func importAudios(from sources: [URL], extraScopes: [URL] = []) {
        guard !isImportingAudio, !sources.isEmpty else {
            for url in extraScopes { url.stopAccessingSecurityScopedResource() }
            return
        }
        isImportingAudio = true
        errorMessage = nil
        importStatus = "กำลังนำเข้า \(sources.count) ไฟล์…"
        logEvent("import start: \(sources.count) file(s)")
        let scoped = sources.map { ($0, $0.startAccessingSecurityScopedResource()) }
        Task { @MainActor [weak self] in
            var added: [QueueItem] = []
            var failed = 0
            var failureDetails: [String] = []
            for (source, _) in scoped {
                var copied: URL?
                do {
                    let destination = try await Task.detached(priority: .userInitiated) {
                        try AudioEngineManager.copyToImportFolder(source)
                    }.value
                    copied = destination
                    // AVAudioPlayerNode streams decoded buffers; the whole PCM track is not loaded into RAM.
                    let candidate = try AVAudioFile(forReading: destination)
                    guard candidate.length > 0, candidate.processingFormat.sampleRate > 0 else {
                        throw NSError(domain: "EQPro.AudioImport", code: 1,
                                      userInfo: [NSLocalizedDescriptionKey: "ไฟล์เสียงว่างหรือข้อมูลเสียงไม่ถูกต้อง"])
                    }
                    added.append(QueueItem(url: destination))
                } catch {
                    if let copied { try? FileManager.default.removeItem(at: copied) }
                    failed += 1
                    failureDetails.append("\(source.lastPathComponent): \(error.localizedDescription)")
                    self?.logEvent("import rejected \(source.lastPathComponent): \(error.localizedDescription)")
                }
            }
            for (url, started) in scoped where started { url.stopAccessingSecurityScopedResource() }
            for url in extraScopes { url.stopAccessingSecurityScopedResource() }
            guard let self else { return }
            self.isImportingAudio = false
            self.importStatus = "นำเข้าสำเร็จ \(added.count) ไฟล์" + (failed > 0 ? " • ไม่สำเร็จ \(failed)" : "")
            self.logEvent("import done: ok=\(added.count) failed=\(failed)")
            if let first = added.first {
                let shouldLoad = self.audioFile == nil || !self.isPlaying
                self.queue.append(contentsOf: added)
                self.persistQueue()
                if shouldLoad, let index = self.queue.firstIndex(of: first) {
                    self.loadQueueItem(at: index, autoplay: false)
                }
            }
            if failed > 0 {
                let details = failureDetails.prefix(2).joined(separator: " | ")
                self.errorMessage = "นำเข้าไม่สำเร็จ \(failed) ไฟล์ (รูปแบบไม่รองรับหรือไฟล์เสีย)" +
                    (details.isEmpty ? "" : ": \(details)")
            }
        }
    }

    nonisolated private static func copyToImportFolder(_ sourceURL: URL) throws -> URL {
        let fileManager = FileManager.default
        let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let importFolder = documents.appendingPathComponent("ImportedAudio", isDirectory: true)
        try fileManager.createDirectory(at: importFolder, withIntermediateDirectories: true)
        let originalName = sourceURL.lastPathComponent
        let base = sourceURL.deletingPathExtension().lastPathComponent
        let ext = sourceURL.pathExtension
        var destination = importFolder.appendingPathComponent(originalName)
        if fileManager.fileExists(atPath: destination.path) {
            let suffix = UUID().uuidString.prefix(8)
            let uniqueName = ext.isEmpty ? "\(base)-\(suffix)" : "\(base)-\(suffix).\(ext)"
            destination = importFolder.appendingPathComponent(uniqueName)
        }
        try fileManager.copyItem(at: sourceURL, to: destination)
        return destination
    }

    private func loadQueueItem(at index: Int, autoplay: Bool) {
        guard queue.indices.contains(index) else { return }
        let item = queue[index]
        do {
            let file = try AVAudioFile(forReading: item.url)
            guard file.length > 0, file.processingFormat.sampleRate > 0 else {
                throw NSError(domain: "EQPro.Queue", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "ไฟล์เสียงว่างหรือข้อมูลเสียงไม่ถูกต้อง"])
            }
            if !isConfigured { try configureGraph() }
            stop()
            crossfadeSkipTrack = nil
            try connectPlayer(player, for: file)
            audioFile = file
            currentFileName = item.name
            duration = Double(file.length) / file.processingFormat.sampleRate
            currentTime = 0
            currentIndex = index
            logEvent("load #\(index + 1) \(item.name) \(Int(file.processingFormat.sampleRate)) Hz \(file.processingFormat.channelCount) ch \(Int(duration)) s")
            updateNowPlaying()
            if autoRecallTone, hasSavedTone { recallToneForCurrentTrack() }
            if autoplay { togglePlayback() }
        } catch {
            errorMessage = "เปิดไฟล์ไม่สำเร็จ: \(error.localizedDescription)"
        }
    }

    /// AVAudioPlayerNode does not convert sample rates, so reconnect it with the file's own format
    /// (the mixer after it converts) whenever consecutive tracks differ.
    private func connectPlayer(_ node: AVAudioPlayerNode, for file: AVAudioFile, pauseEngine: Bool = true) throws {
        let current = node.outputFormat(forBus: 0)
        let wanted = file.processingFormat
        guard current.sampleRate != wanted.sampleRate || current.channelCount != wanted.channelCount else { return }
        let wasRunning = pauseEngine && engine.isRunning
        if wasRunning { engine.pause() }
        if directPlaybackFallback {
            engine.connect(node, to: engine.mainMixerNode, fromBus: 0, toBus: 0, format: wanted)
        } else {
            engine.connect(node, to: signalMixer, fromBus: 0, toBus: node === deckB ? 2 : 0, format: wanted)
        }
        if wasRunning {
            do {
                try engine.start()
            } catch {
                guard directPlaybackFallback else { throw error }
                // Re-negotiate the player's format with the system mixer on routes
                // that cannot restart after a sample-rate/channel-count change.
                logEvent("direct player reconnect retry: \(error.localizedDescription)")
                engine.stop()
                engine.reset()
                engine.disconnectNodeOutput(node)
                engine.connect(node, to: engine.mainMixerNode, format: nil)
                try engine.start()
            }
        }
    }

    // MARK: - Auto DJ crossfade

    private func checkCrossfadeTrigger() {
        guard crossfadeSeconds > 0, !isCrossfading, isPlaying, !loopPlayback, duration > 0,
              crossfadeSkipTrack != currentIndex else { return }
        let window = min(Double(crossfadeSeconds), duration * 0.45)
        guard window >= 0.5, duration - currentTime <= window,
              let next = nextIndex(wrapping: false) else { return }
        startCrossfade(to: next, duration: window)
    }

    private func startCrossfade(to index: Int, duration fade: Double) {
        guard queue.indices.contains(index), !isCrossfading else { return }
        let item = queue[index]
        do {
            let file = try AVAudioFile(forReading: item.url)
            guard file.length > 0, file.processingFormat.sampleRate > 0 else {
                crossfadeSkipTrack = currentIndex
                return
            }
            let outgoing = player
            let incoming = inactiveDeck
            try connectPlayer(incoming, for: file, pauseEngine: false)
            playbackGeneration += 1
            activeDeckIsB.toggle()
            incoming.volume = 0
            audioFile = file
            currentFileName = item.name
            duration = Double(file.length) / file.processingFormat.sampleRate
            currentTime = 0
            scheduledSegmentStartTime = 0
            currentIndex = index
            scheduleFileFromBeginning(file)
            incoming.play()
            fadeOutgoing = outgoing
            isCrossfading = true
            logEvent("crossfade to #\(index + 1) over \(String(format: "%.1f", fade)) s")
            updateNowPlaying()
            let started = Date()
            crossfadeTimer?.invalidate()
            crossfadeTimer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.isCrossfading else { return }
                    let progress = min(1, Date().timeIntervalSince(started) / max(fade, 0.1))
                    let angle = progress * Double.pi / 2
                    self.fadeOutgoing?.volume = Float(cos(angle))
                    self.player.volume = Float(sin(angle))
                    if progress >= 1 { self.finishCrossfadeImmediately() }
                }
            }
        } catch {
            crossfadeSkipTrack = currentIndex
            errorMessage = "เฟดไปเพลงถัดไปไม่สำเร็จ: \(error.localizedDescription)"
        }
    }

    /// Ends a running crossfade at once: the old deck stops and the new one plays at full volume.
    private func finishCrossfadeImmediately() {
        crossfadeTimer?.invalidate()
        crossfadeTimer = nil
        guard isCrossfading else { return }
        isCrossfading = false
        fadeOutgoing?.stop()
        fadeOutgoing?.volume = 1
        fadeOutgoing = nil
        player.volume = 1
    }

    func playQueueItem(at index: Int) { loadQueueItem(at: index, autoplay: true) }

    func nextTrack() {
        if let next = nextIndex(wrapping: true) { loadQueueItem(at: next, autoplay: true) }
    }

    func previousTrack() {
        guard let index = currentIndex else { return }
        if currentTime > 3 { seek(to: 0); return }
        let previous = index > 0 ? index - 1 : (repeatAllQueue ? queue.count - 1 : 0)
        loadQueueItem(at: previous, autoplay: true)
    }

    private func nextIndex(wrapping: Bool) -> Int? {
        guard !queue.isEmpty else { return nil }
        if shuffleEnabled && queue.count > 1 {
            return queue.indices.filter { $0 != currentIndex }.randomElement()
        }
        let next = (currentIndex ?? -1) + 1
        if next < queue.count { return next }
        return (repeatAllQueue || wrapping) ? 0 : nil
    }

    func removeQueueItem(at index: Int) {
        guard queue.indices.contains(index) else { return }
        let item = queue[index]
        if currentIndex == index {
            stop()
            audioFile = nil
            currentFileName = nil
            duration = 0
            currentIndex = nil
        } else if let current = currentIndex, index < current {
            currentIndex = current - 1
        }
        queue.remove(at: index)
        try? FileManager.default.removeItem(at: item.url)
        persistQueue()
        updateNowPlaying()
    }

    func clearQueue() {
        stop()
        audioFile = nil
        currentFileName = nil
        duration = 0
        currentIndex = nil
        for item in queue { try? FileManager.default.removeItem(at: item.url) }
        queue.removeAll()
        persistQueue()
        updateNowPlaying()
    }

    private func persistQueue() {
        UserDefaults.standard.set(queue.map { $0.url.lastPathComponent }, forKey: "eqpro.queue")
    }

    private func restoreQueue() {
        guard let names = UserDefaults.standard.stringArray(forKey: "eqpro.queue") else { return }
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ImportedAudio", isDirectory: true)
        queue = names.compactMap { name in
            let url = folder.appendingPathComponent(name)
            return FileManager.default.fileExists(atPath: url.path) ? QueueItem(url: url) : nil
        }
    }

    /// Called when a track reaches its end (from either scheduling path).
    private func handleTrackFinished(generation: Int) {
        guard playbackGeneration == generation else { return }
        if loopPlayback, let file = audioFile {
            playbackGeneration += 1
            scheduledSegmentStartTime = 0
            currentTime = 0
            scheduleFileFromBeginning(file)
            player.play()
            return
        }
        if let next = nextIndex(wrapping: false) {
            loadQueueItem(at: next, autoplay: true)
            return
        }
        isPlaying = false
        currentTime = 0
        stopProgressTimer()
        updateNowPlaying()
    }

    // MARK: - Lock screen / Control Center

    private func configureRemoteCommands() {
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in if self?.isPlaying == false { self?.togglePlayback() } }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in if self?.isPlaying == true { self?.togglePlayback() } }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayback() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.nextTrack() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previousTrack() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Task { @MainActor in self?.seek(to: position) }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard audioFile != nil, let name = currentFileName else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: name,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
    }

    // MARK: - Auto trim (safe mode) and backup

    private func startAutoTrim() {
        autoTrimTimer?.invalidate()
        autoTrimTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.runAutoTrim() }
        }
    }

    private func stopAutoTrim() {
        autoTrimTimer?.invalidate()
        autoTrimTimer = nil
        autoTrimActive = false
    }

    private func runAutoTrim() {
        guard autoTrimEnabled, isPlaying else { autoTrimActive = false; return }
        let peak = outputPeak
        if peak > -1.0 {
            trimGain = max(-12, trimGain - min(3.0, (peak + 1.0) + 0.25))
            autoTrimActive = true
        } else {
            if peak < -4.0, trimGain < 0 { trimGain = min(0, trimGain + 0.05) }
            autoTrimActive = false
        }
    }

    // MARK: - EQ monitoring: solo / mute of chosen frequencies

    /// Band whose detail card is open in the EQ tab (index into the 31 frequencies).
    @Published var selectedEQBand = 15
    @Published private(set) var soloBand: Int?
    @Published private(set) var mutedBands: Set<Int> = []
    /// 0 narrow, 1 normal (about 1/3 octave), 2 wide
    @Published var monitorWidth = 1 { didSet { pushMonitor() } }
    /// Makeup gain for SOLO (a single frequency slice is far quieter than the whole song).
    @Published var soloBoostDB: Double = {
        let saved = UserDefaults.standard.object(forKey: "eqpro.soloBoostDB") as? Double
        return saved ?? 12
    }() {
        didSet {
            UserDefaults.standard.set(soloBoostDB, forKey: "eqpro.soloBoostDB")
            pushMonitor()
        }
    }

    func toggleSolo(_ band: Int) {
        guard frequencies.indices.contains(band) else { return }
        soloBand = (soloBand == band) ? nil : band
        pushMonitor()
        logEvent("solo " + (soloBand.map { "band \($0 + 1) \(Int(frequencies[$0])) Hz" } ?? "off"))
    }

    func toggleMute(_ band: Int) {
        guard frequencies.indices.contains(band) else { return }
        if mutedBands.contains(band) { mutedBands.remove(band) } else { mutedBands.insert(band) }
        pushMonitor()
        logEvent("mute bands: \(mutedBands.sorted().map { String($0 + 1) }.joined(separator: ","))")
    }

    func clearMonitor() {
        soloBand = nil
        mutedBands.removeAll()
        pushMonitor()
        logEvent("monitor cleared")
    }

    var monitorIsActive: Bool { soloBand != nil || !mutedBands.isEmpty }

    private func pushMonitor() {
        var mask: UInt32 = 0
        for band in mutedBands where band < 32 { mask |= UInt32(1) << UInt32(band) }
        let solo: Float = soloBand.map { frequencies[$0] } ?? 0
        lrDSP.setMonitor(solo: solo, muteMask: mask, width: monitorWidth, soloGainDB: Float(soloBoostDB))
    }

    // MARK: - Factory presets and per-track tone

    func applyFactoryPreset(_ name: String, strong: Bool) {
        guard let gains = FactoryPresets.gains(for: name, strong: strong) else { return }
        recordEQUndo()
        rightBandGains = gains
        bandGains = gains
    }

    private var toneKey: String? { currentFileName.map { "eqpro.tone." + $0 } }

    var hasSavedTone: Bool {
        _ = toneRevision
        guard let key = toneKey else { return false }
        return UserDefaults.standard.data(forKey: key) != nil
    }

    func saveToneForCurrentTrack() {
        guard let key = toneKey else { errorMessage = "เลือกเพลงก่อนจำโทน"; return }
        saveScene(key: key)
        toneRevision += 1
    }

    func recallToneForCurrentTrack() {
        guard let key = toneKey, UserDefaults.standard.data(forKey: key) != nil else {
            errorMessage = "เพลงนี้ยังไม่มีโทนที่จำไว้"
            return
        }
        recallScene(key: key)
    }

    // MARK: - Diagnostics

    func logEvent(_ text: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        eventLog.append(formatter.string(from: Date()) + "  " + text)
        if eventLog.count > 60 { eventLog.removeFirst(eventLog.count - 60) }
    }

    /// Plain-text snapshot of the audio state, meant to be copied and sent when something is wrong.
    func diagnosticsReport() -> String {
        var lines: [String] = []
        lines.append("EQ Pro diagnostics \(BuildInfo.detail)")
        lines.append("engine running: \(engine.isRunning)  configured: \(isConfigured)")
        let outFormat = engine.outputNode.outputFormat(forBus: 0)
        lines.append("output: \(Int(outFormat.sampleRate)) Hz, \(outFormat.channelCount) ch")
        let route = AVAudioSession.sharedInstance().currentRoute.outputs.map { $0.portName + " (" + $0.portType.rawValue + ")" }
        lines.append("route: " + (route.isEmpty ? "none" : route.joined(separator: ", ")))
        lines.append("DSP node: \(dspInGraph ? "in graph" : (lrDSP.isAvailable ? "not in graph" : "UNAVAILABLE"))")
        if isConfigured {
            let rateA = Int(deckA.outputFormat(forBus: 0).sampleRate)
            let rateB = Int(deckB.outputFormat(forBus: 0).sampleRate)
            lines.append("deck A: \(rateA) Hz  deck B: \(rateB) Hz  active: \(activeDeckIsB ? "B" : "A")")
        } else {
            lines.append("decks: not connected yet")
        }
        lines.append("playing: \(isPlaying)  file: \(currentFileName ?? "-")  \(Int(currentTime)) / \(Int(duration)) s")
        lines.append("queue: \(queue.count)  index: \(currentIndex.map { String($0 + 1) } ?? "-")  shuffle: \(shuffleEnabled)  repeat all: \(repeatAllQueue)  loop: \(loopPlayback)")
        lines.append("auto DJ: \(autoDJEnabled)  crossfade: \(crossfadeSeconds) s  crossfading: \(isCrossfading)")
        lines.append("EQ linked: \(eqLinked)  param linked: \(paramLinked)  listen: \(listenMode.label)")
        lines.append("DSP on: \(dspEnabled)  EQ on: \(isEQEnabled)  param on: \(paramEnabled)  xover on: \(crossoverEnabled)")
        lines.append("master: \(String(format: "%.1f", masterGain)) dB  trim: \(String(format: "%.1f", trimGain)) dB  auto trim: \(autoTrimEnabled)")
        lines.append("peak: \(String(format: "%.1f", outputPeak)) dBFS  rms: \(String(format: "%.1f", outputRMS)) dBFS")
        lines.append("import: " + (importStatus.isEmpty ? "-" : importStatus))
        lines.append("--- events (newest last) ---")
        lines.append(contentsOf: eventLog.isEmpty ? ["(none)"] : eventLog)
        return lines.joined(separator: "\n")
    }

    func clearEventLog() { eventLog.removeAll() }

    private func pushListen() {
        var code: Int = listenMode.rawValue
        if !listenMirror {
            if code == 3 { code = 5 } else if code == 4 { code = 6 }
        }
        lrDSP.setListenMode(code)
    }

    /// Output latency reported by iOS for the current route, in milliseconds.
    var reportedOutputLatencyMs: Double { AVAudioSession.sharedInstance().outputLatency * 1000 }

    func saveBackup() { saveScene(key: "eqpro.scene.backup") }
    func restoreBackup() { recallScene(key: "eqpro.scene.backup") }

    // MARK: - Preset sharing

    func importSharedPreset(code: String) {
        guard let preset = PresetSharing.preset(fromCode: code) else {
            errorMessage = "รหัสพรีเซ็ตไม่ถูกต้อง หรือไม่ใช่รหัสของ EQ Pro"
            return
        }
        var existing = presetLibrary
        existing.removeAll { $0.name == preset.name }
        existing.append(preset)
        persistPresets(existing)
    }

    private func scheduleFileFromBeginning(_ file: AVAudioFile) {
        let generation = playbackGeneration
        player.scheduleFile(file, at: nil) { [weak self] in
            Task { @MainActor in self?.handleTrackFinished(generation: generation) }
        }
    }

    func togglePlayback() {
        if isPlaying {
            finishCrossfadeImmediately()
            updatePlaybackPositionFromRenderClock()
            player.pause()
            isPlaying = false
            stopProgressTimer()
            updateNowPlaying()
            return
        }
        guard let file = audioFile else {
            errorMessage = "กรุณาเลือกไฟล์เสียงก่อน"
            return
        }
        do {
            if !engine.isRunning { try engine.start() }
            if player.isPlaying == false && currentTime == 0 {
                scheduledSegmentStartTime = 0
                scheduleFileFromBeginning(file)
            } else if !player.isPlaying && currentTime > 0 {
                // AVAudioPlayerNode pause/resume preserves its scheduled segment.
            }
            player.play()
            isPlaying = true
            startProgressTimer()
            updateNowPlaying()
        } catch {
            errorMessage = "เริ่มเล่นเสียงไม่สำเร็จ: \(error.localizedDescription)"
        }
    }

    func stop() {
        finishCrossfadeImmediately()
        playbackGeneration += 1
        player.stop()
        isPlaying = false
        currentTime = 0
        scheduledSegmentStartTime = 0
        stopProgressTimer()
        updateNowPlaying()
    }

    func seek(to seconds: TimeInterval) {
        guard let file = audioFile else { return }
        finishCrossfadeImmediately()
        if !engine.isRunning {
            do { try engine.start() }
            catch { errorMessage = "เริ่ม Audio Engine เพื่อเลื่อนตำแหน่งไม่สำเร็จ: \(error.localizedDescription)"; return }
        }
        let sampleRate = file.processingFormat.sampleRate
        playbackGeneration += 1
        let generation = playbackGeneration
        let frame = AVAudioFramePosition(max(0, min(seconds, duration)) * sampleRate)
        let remaining = AVAudioFrameCount(max(0, file.length - frame))
        player.stop()
        currentTime = Double(frame) / sampleRate
        scheduledSegmentStartTime = currentTime
        guard remaining > 0 else { isPlaying = false; stopProgressTimer(); return }
        player.scheduleSegment(file, startingFrame: frame, frameCount: remaining, at: nil) { [weak self] in
            Task { @MainActor in self?.handleTrackFinished(generation: generation) }
        }
        player.play()
        isPlaying = true
        startProgressTimer()
        updateNowPlaying()
    }

    private func recordEQUndo() {
        guard !isBandEditInProgress else { return }
        eqUndoStack.append(bandGains + rightBandGains)
        if eqUndoStack.count > 50 { eqUndoStack.removeFirst(eqUndoStack.count - 50) }
        eqRedoStack.removeAll(keepingCapacity: true)
        updateEQHistoryAvailability()
    }

    func beginBandEdit() {
        guard !isBandEditInProgress else { return }
        isBandEditInProgress = true
        eqUndoStack.append(bandGains + rightBandGains)
        if eqUndoStack.count > 50 { eqUndoStack.removeFirst(eqUndoStack.count - 50) }
        eqRedoStack.removeAll(keepingCapacity: true)
        updateEQHistoryAvailability()
    }

    func endBandEdit() { isBandEditInProgress = false }

    private func updateEQHistoryAvailability() {
        canUndoEQ = !eqUndoStack.isEmpty
        canRedoEQ = !eqRedoStack.isEmpty
    }

    func undoEQ() {
        guard let previous = eqUndoStack.popLast() else { return }
        eqRedoStack.append(bandGains + rightBandGains)
        restoreEQSnapshot(previous)
        updateEQHistoryAvailability()
    }

    func redoEQ() {
        guard let next = eqRedoStack.popLast() else { return }
        eqUndoStack.append(bandGains + rightBandGains)
        restoreEQSnapshot(next)
        updateEQHistoryAvailability()
    }

    private func restoreEQSnapshot(_ snapshot: [Double]) {
        let count = frequencies.count
        if snapshot.count == count * 2 {
            rightBandGains = Array(snapshot[count...])
            bandGains = Array(snapshot[..<count])
        } else if snapshot.count == count {
            bandGains = snapshot
        }
    }

    func setBand(_ index: Int, gain: Double, right: Bool = false) {
        guard bandGains.indices.contains(index) else { return }
        if right && !eqLinked {
            var values = rightBandGains
            values[index] = gain
            rightBandGains = values
        } else {
            var values = bandGains
            values[index] = gain
            bandGains = values
        }
    }

    /// Copies one channel's graphic-EQ curve to the other. Only meaningful while unlinked.
    func copyEQChannel(fromLeft: Bool) {
        guard !eqLinked else { return }
        recordEQUndo()
        if fromLeft { rightBandGains = bandGains } else { bandGains = rightBandGains }
    }

    func resetEQ() {
        recordEQUndo()
        paramGain = [0, 0, 0, 0]
        if !paramLinked {
            if paramEditsRight { paramLeftG = [0, 0, 0, 0] } else { paramRightG = [0, 0, 0, 0] }
            updateParametric()
        }
        masterGain = 0
        trimGain = 0
        hpfFrequency = 20
        lpfFrequency = 20000
        crossoverEnabled = false
        rightBandGains = Array(repeating: 0, count: 31)
        bandGains = Array(repeating: 0, count: 31)
        masterGain = 0
        isEQEnabled = true
    }

    func savePreset(named name: String) {
        let preset = EQPreset(name: name, gains: bandGains, masterGain: masterGain, scene: currentScene())
        var presets = presetLibrary
        presets.removeAll { $0.name == name }
        presets.append(preset)
        persistPresets(presets)
    }

    func loadPreset(_ preset: EQPreset) {
        recordEQUndo()
        if let scene = preset.scene {
            applyScene(scene)
            return
        }
        if preset.gains.count == frequencies.count {
            bandGains = preset.gains
        } else if preset.gains.count == 10 {
            var expanded = Array(repeating: 0.0, count: frequencies.count)
            let legacyIndices = [2, 5, 8, 11, 14, 17, 20, 23, 26, 29]
            for (oldIndex, newIndex) in legacyIndices.enumerated() {
                expanded[newIndex] = preset.gains[oldIndex]
            }
            bandGains = expanded
        } else {
            bandGains = Array(repeating: 0, count: frequencies.count)
        }
        masterGain = preset.masterGain
        isEQEnabled = true
    }

    func exportPresetsJSON() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(loadPresets()) else { return "[]" }
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    func importPresetsJSON(_ source: String) {
        guard let data = source.data(using: .utf8),
              let incoming = try? JSONDecoder().decode([EQPreset].self, from: data) else {
            errorMessage = "ไฟล์หรือข้อความพรีเซ็ต JSON ไม่ถูกต้อง"
            return
        }
        let valid = incoming.compactMap { PresetSharing.sanitized($0) }
        guard !valid.isEmpty else {
            errorMessage = "ไม่พบพรีเซ็ตที่ถูกต้องในข้อมูลที่นำเข้า"
            return
        }
        var existing = presetLibrary
        for preset in valid {
            existing.removeAll { $0.name == preset.name }
            existing.append(preset)
        }
        persistPresets(existing)
    }

    func deletePreset(named name: String) {
        var presets = presetLibrary
        presets.removeAll { $0.name == name }
        persistPresets(presets)
    }

    func loadPresets() -> [EQPreset] {
        guard let data = UserDefaults.standard.data(forKey: "eqpro.presets"),
              let presets = try? JSONDecoder().decode([EQPreset].self, from: data) else { return [] }
        return presets
    }

    private func persistPresets(_ presets: [EQPreset]) {
        guard let data = try? JSONEncoder().encode(presets) else {
            errorMessage = "บันทึกคลังพรีเซ็ตไม่สำเร็จ"
            return
        }
        UserDefaults.standard.set(data, forKey: "eqpro.presets")
        presetLibrary = presets
    }

    private func updateBands() {
        let count = min(frequencies.count, bandGains.count, rightBandGains.count)
        if eqLinked && rightBandGains != bandGains {
            rightBandGains = bandGains   // didSet re-enters updateBands with equal arrays
            return
        }
        for index in 0..<count {
            if postedLeftGains[index] != bandGains[index] {
                postedLeftGains[index] = bandGains[index]
                lrDSP.setGraphicGain(bandGains[index], band: index, right: false)
            }
            if eqLinked {
                postedRightGains[index] = bandGains[index]   // DSP mirrors left to right while linked
            } else if postedRightGains[index] != rightBandGains[index] {
                postedRightGains[index] = rightBandGains[index]
                lrDSP.setGraphicGain(rightBandGains[index], band: index, right: true)
            }
        }
    }

    private func updateEQState() {
        lrDSP.setGraphicBypassed(!isEQEnabled || !dspEnabled)
    }

    private func updateMasterGain() {
        updateTrim()
    }

    private func startProgressTimer() {
        stopProgressTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPlaying else { return }
                self.updatePlaybackPositionFromRenderClock()
                self.checkCrossfadeTrigger()
            }
        }
    }

    private func updatePlaybackPositionFromRenderClock() {
        guard let renderTime = player.lastRenderTime,
              let playerTime = player.playerTime(forNodeTime: renderTime) else { return }
        let sampleRate = playerTime.sampleRate
        guard sampleRate > 0 else { return }
        let elapsed = Double(playerTime.sampleTime) / sampleRate
        guard elapsed.isFinite, elapsed >= 0 else { return }
        currentTime = min(duration, max(scheduledSegmentStartTime, scheduledSegmentStartTime + elapsed))
    }

    private func stopProgressTimer() {
        timer?.invalidate()
        timer = nil
    }

    func formattedTime(_ value: TimeInterval) -> String {
        guard value.isFinite else { return "0:00" }
        let seconds = max(0, Int(value))
        let remainder = seconds % 60
        let padded = remainder < 10 ? "0\(remainder)" : "\(remainder)"
        return "\(seconds / 60):\(padded)"
    }
}

private final class MicAnalysisModeState {
    private let lock = NSLock()
    private var mode = "Stereo"
    func set(_ value: String) { lock.lock(); mode = value; lock.unlock() }
    func snapshot() -> String { lock.lock(); defer { lock.unlock() }; return mode }
}


private final class SignalRenderState {
    private let lock = NSLock()
    private var enabled = false
    private var frequency = 1000.0
    private var level = -18.0
    private var type = "Sine"
    func set(enabled: Bool? = nil, frequency: Double? = nil, level: Double? = nil, type: String? = nil) {
        lock.lock(); defer { lock.unlock() }
        if let enabled { self.enabled = enabled }
        if let frequency { self.frequency = max(20, min(20000, frequency)) }
        if let level { self.level = max(-60, min(0, level)) }
        if let type { self.type = type }
    }
    func snapshot() -> (Bool, Double, Double, String) {
        lock.lock(); defer { lock.unlock() }
        return (enabled, frequency, level, type)
    }
}

struct EQScene: Codable {
    let gains: [Double]
    let masterGain: Double
    let trimGain: Double
    let eqEnabled: Bool
    let paramEnabled: Bool
    let paramFrequency: [Double]
    let paramGain: [Double]
    let paramQ: [Double]
    let crossoverEnabled: Bool
    let hpf: Double
    let lpf: Double
    let dynamicsEnabled: Bool
    let dynamicsThreshold: Double
    let dynamicsHeadroom: Double
    // Added with the independent L/R EQ; optional so older saved scenes and presets still decode.
    var rightGains: [Double]? = nil
    var eqLinked: Bool? = nil
    var paramRightFrequency: [Double]? = nil
    var paramRightGain: [Double]? = nil
    var paramRightQ: [Double]? = nil
    var paramLinked: Bool? = nil
}

struct EQPreset: Codable, Identifiable {
    var id: String { name }
    let name: String
    let gains: [Double]
    let masterGain: Double
    let scene: EQScene?

    init(name: String, gains: [Double], masterGain: Double, scene: EQScene? = nil) {
        self.name = name
        self.gains = gains
        self.masterGain = masterGain
        self.scene = scene
    }
}

struct QueueItem: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    var name: String { url.lastPathComponent }
}

enum ListenMode: Int, CaseIterable, Identifiable {
    case stereo, mono, side, left, right
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .stereo: return "Stereo"
        case .mono: return "Mono"
        case .side: return "Side"
        case .left: return "Left"
        case .right: return "Right"
        }
    }
}

/// Apple's dynamics processor. `AVAudioUnitDynamicsProcessor` is not in the iOS SDK,
/// so the same Audio Unit is created by component description and its parameters set directly.
final class DynamicsProcessorNode: AVAudioUnitEffect {
    override convenience init() {
        let description = AudioComponentDescription(
            componentType: kAudioUnitType_Effect,
            componentSubType: kAudioUnitSubType_DynamicsProcessor,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0)
        self.init(audioComponentDescription: description)
    }

    /// dB, the unit accepts -40...20.
    var threshold: Float = -20 {
        didSet { setParameter(kDynamicsProcessorParam_Threshold, min(max(threshold, -40), 20)) }
    }

    /// dB, the unit accepts 0.1...40.
    var headRoom: Float = 5 {
        didSet { setParameter(kDynamicsProcessorParam_HeadRoom, min(max(headRoom, 0.1), 40)) }
    }

    private func setParameter(_ parameter: AudioUnitParameterID, _ value: Float) {
        AudioUnitSetParameter(audioUnit, parameter, kAudioUnitScope_Global, 0, value, 0)
    }
}

/// Meter data that changes many times per second. Only small "live" views observe this object.
@MainActor
final class MeterHub: ObservableObject {
    /// Which analyzer views are visible; the audio tap only computes what is needed.
    let demand = MeterDemand()
    /// Top frequency of the analyzer for the current sample rate (not published; read when drawing).
    var highFrequency: Double = 22_800
    @Published var currentTime: TimeInterval = 0
    @Published var averageSpectrum: [Double] = Array(repeating: -90, count: 64)
    @Published var peakHoldSpectrum: [Double] = Array(repeating: -90, count: 64)
    @Published var outputRMS: Double = -120
    @Published var outputPeak: Double = -120
    @Published var micRMS: Double = -120
    @Published var micSpectrum: [Double] = Array(repeating: -90, count: 31)
    @Published var stereoCorrelation: Double = 0
    @Published var spectrum: [Double] = Array(repeating: -90, count: 64)
    @Published var leftSpectrum: [Double] = Array(repeating: -90, count: 64)
    @Published var rightSpectrum: [Double] = Array(repeating: -90, count: 64)
    @Published var preSpectrum: [Double] = Array(repeating: -90, count: 64)
}
