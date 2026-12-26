import Foundation

// ---------- tiny test framework ----------
var failures: [String] = []
var checks = 0
func check(_ cond: Bool, _ msg: @autoclosure () -> String) {
    checks += 1
    if !cond { failures.append(msg()) }
}
var seed: UInt64 = 1
func rnd() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 33) / Double(1 << 31) }

func sine(_ f: Double, sr: Double, frames: Int, amp: Double = 0.25) -> [Float] {
    (0..<frames).map { Float(amp * sin(2 * Double.pi * f * Double($0) / sr)) }
}
func rmsDB(_ x: ArraySlice<Float>) -> Double {
    var s = 0.0; for v in x { s += Double(v) * Double(v) }
    return 10 * log10(max(s / Double(max(x.count, 1)), 1e-30))
}
/// gain in dB of a processor on a sine, measured after the transient
func interleave(_ l: [Float], _ r: [Float]) -> [Float] { var o = [Float](); o.reserveCapacity(l.count * 2); for i in 0..<l.count { o.append(l[i]); o.append(r[i]) }; return o }
func channel(_ x: [Float], _ c: Int, _ n: Int = 2) -> [Float] { stride(from: c, to: x.count, by: n).map { x[$0] } }
func gainDB(_ inp: [Float], _ out: [Float], skip: Int) -> Double { rmsDB(out[skip...]) - rmsDB(inp[skip...]) }

func runEQ(_ eq: inout StereoEQDSP, l: [Float], r: [Float]) -> ([Float], [Float]) {
    var buf = interleave(l, r)
    buf.withUnsafeMutableBufferPointer { eq.processInterleaved($0, frameCount: l.count, channelCount: 2) }
    return (channel(buf, 0), channel(buf, 1))
}
let freqs = StereoEQDSP.standard31Frequencies
func bandIndex(_ f: Float) -> Int { freqs.firstIndex(of: f)! }

// ---------- renderer harness ----------
final class Bufs {
    let channels: Int, frames: Int, interleaved: Bool
    var data: [UnsafeMutablePointer<Float>] = []
    var list: UnsafeMutablePointer<AudioBufferList>
    var storage: UnsafeMutablePointer<AudioBuffer>
    init(channels: Int, frames: Int, interleaved: Bool = false) {
        self.channels = channels; self.frames = frames; self.interleaved = interleaved
        let n = interleaved ? 1 : channels
        storage = .allocate(capacity: n)
        for i in 0..<n {
            let count = interleaved ? frames * channels : frames
            let p = UnsafeMutablePointer<Float>.allocate(capacity: count); p.initialize(repeating: 0, count: count)
            data.append(p)
            storage[i] = AudioBuffer(mNumberChannels: UInt32(interleaved ? channels : 1), mDataByteSize: UInt32(count * 4), mData: UnsafeMutableRawPointer(p))
        }
        list = .allocate(capacity: 1)
        list.initialize(to: AudioBufferList(mNumberBuffers: UInt32(n), storage: storage))
    }
    func load(_ chans: [[Float]], offset: Int = 0, count: Int? = nil) {
        let c = count ?? frames
        for ch in 0..<channels { for f in 0..<c {
            let v = chans[ch][offset + f]
            if interleaved { data[0][f * channels + ch] = v } else { data[ch][f] = v }
        } }
    }
    func read(_ ch: Int, count: Int? = nil) -> [Float] {
        let c = count ?? frames
        return (0..<c).map { interleaved ? data[0][$0 * channels + ch] : data[ch][$0] }
    }
}
func render(_ r: StereoDSPRenderer, _ chans: [[Float]], block: Int, interleaved: Bool = false) -> [[Float]] {
    let n = chans[0].count
    let b = Bufs(channels: chans.count, frames: block, interleaved: interleaved)
    var out = Array(repeating: [Float](), count: chans.count)
    var pos = 0
    while pos < n {
        let c = min(block, n - pos)
        b.load(chans, offset: pos, count: c)
        r.process(b.list, frameCount: c)
        for ch in 0..<chans.count { out[ch].append(contentsOf: b.read(ch, count: c)) }
        pos += c
    }
    return out
}
let mb = DSPCommandMailbox.shared
func makeRenderer(sr: Double = 48000, _ cmds: [DSPCommand] = []) -> StereoDSPRenderer {
    let r = StereoDSPRenderer(); r.prepare(sampleRate: sr, maximumFrames: 4096)
    for c in cmds { mb.post(c) }
    return r
}
func settle(_ r: StereoDSPRenderer) { _ = render(r, [[Float](repeating: 0, count: 64), [Float](repeating: 0, count: 64)], block: 64) }
func maxDiff(_ a: [Float], _ b: [Float]) -> Float { zip(a, b).map { abs($0 - $1) }.max() ?? 0 }

// ======================================================================
func round1() { // pass-through
    for sr in [44100.0, 48000, 96000] {
        for ch in [1, 2] {
            let x = sine(997, sr: sr, frames: 4800)
            let chans = Array(repeating: x, count: ch)
            let r = makeRenderer(sr: sr)
            let y = render(r, chans, block: 512)
            check(maxDiff(x, y[0]) == 0, "R1 default chain not bit-exact sr=\(sr) ch=\(ch): \(maxDiff(x, y[0]))")
            // enabled but flat
            let r2 = makeRenderer(sr: sr, [.graphicBypassed(false), .paramBypassed(false), .crossoverBypassed(false), .crossover(hpf: 20, lpf: 20000, hpfActive: false, lpfActive: false)])
            let y2 = render(r2, chans, block: 512)
            check(maxDiff(x, y2[0]) < 1e-4, "R1 flat-enabled chain deviates sr=\(sr) ch=\(ch): \(maxDiff(x, y2[0]))")
        }
    }
    // interleaved layout
    let x = sine(440, sr: 48000, frames: 2000)
    let y = render(makeRenderer(), [x, x], block: 256, interleaved: true)
    check(maxDiff(x, y[1]) == 0, "R1 interleaved path altered signal")
}
func round2() { // graphic EQ gains
    let sr: Float = 48000
    for (f, g) in [(Float(1000), Float(12)), (Float(100), Float(-9)), (Float(8000), Float(6)), (Float(31.5), Float(10))] {
        var eq = StereoEQDSP(sampleRate: sr); eq.setLinked(false)
        eq.setGain(g, at: bandIndex(f), channel: .left)
        let x = sine(Double(f), sr: Double(sr), frames: 48000)
        let (l, r) = runEQ(&eq, l: x, r: x)
        let gl = gainDB(x, l, skip: 24000), gr = gainDB(x, r, skip: 24000)
        check(abs(gl - Double(g)) < 0.6, "R2 \(f) Hz expected \(g) dB got \(gl)")
        check(abs(gr) < 0.05, "R2 right channel moved by \(gr) dB when only left changed")
    }
    // far-away frequency barely affected
    var eq = StereoEQDSP(sampleRate: sr); eq.setLinked(false); eq.setGain(12, at: bandIndex(1000), channel: .left)
    let x = sine(100, sr: 48000, frames: 48000); let (l, _) = runEQ(&eq, l: x, r: x)
    check(abs(gainDB(x, l, skip: 24000)) < 1.0, "R2 +12 dB at 1k leaks into 100 Hz")
}
func round3() { // link logic
    var eq = StereoEQDSP(sampleRate: 48000); eq.setLinked(true)
    eq.setGain(8, at: 10, channel: .left)
    let x = sine(Double(freqs[10]), sr: 48000, frames: 24000)
    var (l, r) = runEQ(&eq, l: x, r: x)
    check(abs(gainDB(x, l, skip: 12000) - gainDB(x, r, skip: 12000)) < 0.01, "R3 linked channels differ")
    eq.setLinked(false); eq.setGain(-6, at: 10, channel: .right)
    (l, r) = runEQ(&eq, l: x, r: x)
    check(abs(gainDB(x, l, skip: 12000) - 8) < 0.6, "R3 left changed after unlinking: \(gainDB(x, l, skip: 12000))")
    check(abs(gainDB(x, r, skip: 12000) + 6) < 0.6, "R3 right independent value wrong: \(gainDB(x, r, skip: 12000))")
    eq.copy(from: .left, to: .right)
    (l, r) = runEQ(&eq, l: x, r: x)
    check(abs(gainDB(x, r, skip: 12000) - 8) < 0.6, "R3 copy L->R failed")
    var pe = StereoParametricEQDSP(sampleRate: 48000); pe.setLinked(true)
    pe.setBand(ParametricEQBand(frequency: 1000, gainDB: 5, q: 1), at: 2, channel: .left)
    check(abs(pe.responseDB(frequency: 1000, channel: .right) - 5) < 0.2, "R3 parametric linked right not following")
    pe.setLinked(false)
    pe.setBand(ParametricEQBand(frequency: 1000, gainDB: -4, q: 1), at: 2, channel: .right)
    check(abs(pe.responseDB(frequency: 1000, channel: .left) - 5) < 0.2 && abs(pe.responseDB(frequency: 1000, channel: .right) + 4) < 0.2, "R3 parametric unlinked not independent")
}
func round4() { // parametric measured vs analytic
    for (f, g, q) in [(Float(1000), Float(6), Float(1)), (Float(250), Float(-8), Float(2)), (Float(8000), Float(9), Float(0.7))] {
        var pe = StereoParametricEQDSP(sampleRate: 48000); pe.setLinked(false)
        pe.setBand(ParametricEQBand(frequency: f, gainDB: g, q: q), at: 1, channel: .left)
        let x = sine(Double(f), sr: 48000, frames: 48000)
        var buf = interleave(x, x)
        buf.withUnsafeMutableBufferPointer { pe.processInterleaved($0, frameCount: x.count, channelCount: 2) }
        let gl = gainDB(x, channel(buf, 0), skip: 24000), gr = gainDB(x, channel(buf, 1), skip: 24000)
        check(abs(gl - Double(g)) < 0.4, "R4 param \(f)Hz \(g)dB measured \(gl)")
        check(abs(gl - Double(pe.responseDB(frequency: f, channel: .left))) < 0.3, "R4 measured vs analytic differ")
        check(abs(gr) < 0.05, "R4 right channel affected \(gr)")
    }
}
struct Split { let low: [Float]; let high: [Float] }
func round5() { // LR4 crossover
    func measure(_ freq: Float, _ f: Double, _ pick: (Split) -> [Float]) -> Double {
        var c = StereoCrossoverDSP(sampleRate: 48000, frequency: freq)
        let x = sine(f, sr: 48000, frames: 48000)
        let inter = interleave(x, x)
        var low = [Float](repeating: 0, count: inter.count), high = low
        inter.withUnsafeBufferPointer { i in low.withUnsafeMutableBufferPointer { lo in high.withUnsafeMutableBufferPointer { hi in
            c.processInterleaved(i, lowOutput: lo, highOutput: hi, frameCount: x.count, channelCount: 2) } } }
        let out = pick(Split(low: channel(low, 0), high: channel(high, 0)))
        return gainDB(x, out, skip: 24000)
    }
    check(abs(measure(1000, 1000) { $0.high } + 6.02) < 0.5, "R5 HPF -6 dB at crossover")
    check(abs(measure(1000, 1000) { $0.low } + 6.02) < 0.5, "R5 LPF -6 dB at crossover")
    check(measure(1000, 125) { $0.high } < -55, "R5 HPF 3 octaves below: \(measure(1000, 125) { $0.high })")
    check(measure(1000, 8000) { $0.low } < -55, "R5 LPF 3 octaves above")
    check(abs(measure(1000, 8000) { $0.high }) < 0.3, "R5 HPF passband")
    check(abs(measure(1000, 125) { $0.low }) < 0.3, "R5 LPF passband")
    for f in [100.0, 700, 1000, 1500, 5000] {   // LR4 low+high keeps magnitude (all-pass sum)
        let s = measure(1000, f) { s in zip(s.low, s.high).map { $0 + $1 } }
        check(abs(s) < 0.5, "R5 low+high sum \(f) Hz = \(s) dB")
    }
    // slope between 250 and 500 Hz of the HPF should be about 24 dB/oct
    let slope = measure(1000, 500) { $0.high } - measure(1000, 250) { $0.high }
    check(slope > 20 && slope < 28, "R5 HPF slope \(slope) dB/oct")
    // 20 kHz cutoff accepted at 48k
    var c = StereoCrossoverDSP(sampleRate: 48000, frequency: 20000); c.setFrequency(20000)
    let x = sine(1000, sr: 48000, frames: 9600); let inter = interleave(x, x)
    var lo = [Float](repeating: 0, count: inter.count), hi = lo
    inter.withUnsafeBufferPointer { i in lo.withUnsafeMutableBufferPointer { a in hi.withUnsafeMutableBufferPointer { b in c.processInterleaved(i, lowOutput: a, highOutput: b, frameCount: x.count, channelCount: 2) } } }
    check(!lo.contains { !$0.isFinite }, "R5 20 kHz LPF produced NaN")
    let hf = sine(15000, sr: 48000, frames: 9600); let hfi = interleave(hf, hf)
    var lo2 = [Float](repeating: 0, count: hfi.count), hi2 = lo2
    hfi.withUnsafeBufferPointer { i in lo2.withUnsafeMutableBufferPointer { a in hi2.withUnsafeMutableBufferPointer { b in c.processInterleaved(i, lowOutput: a, highOutput: b, frameCount: hf.count, channelCount: 2) } } }
    check(abs(gainDB(hf, channel(lo2, 0), skip: 4800)) < 1.5, "R5 15 kHz should pass a 20 kHz LPF, got \(gainDB(hf, channel(lo2, 0), skip: 4800)) dB")
    check(abs(gainDB(x, channel(lo, 0), skip: 4800)) < 0.5, "R5 LPF 20k should pass 1 kHz")
}
func round6() { // renderer: commands, listen, polarity, gain, crossover wiring
    let x = sine(1000, sr: 48000, frames: 9600), y = sine(1000, sr: 48000, frames: 9600, amp: 0.1).map { $0 * 0.5 }
    let L = x, R = zip(x, y).map { $0 - $1 }  // distinct channels
    func run(_ cmds: [DSPCommand], block: Int = 480) -> [[Float]] { render(makeRenderer(cmds), [L, R], block: block) }
    let mono = run([.listenMode(1)]); let side = run([.listenMode(2)]); let left = run([.listenMode(3)]); let right = run([.listenMode(4)])
    for i in stride(from: 0, to: L.count, by: 97) {
        check(abs(mono[0][i] - (L[i] + R[i]) * 0.5) < 1e-6 && mono[0][i] == mono[1][i], "R6 mono")
        check(abs(side[0][i] - (L[i] - R[i]) * 0.5) < 1e-6 && side[0][i] == side[1][i], "R6 side")
        check(left[1][i] == L[i] && right[0][i] == R[i], "R6 left/right listen")
    }
    let leftOnly = run([.listenMode(5)]); let rightOnly = run([.listenMode(6)])
    for i in stride(from: 0, to: L.count, by: 89) {
        check(leftOnly[0][i] == L[i] && leftOnly[1][i] == 0, "R6 left-only must silence the right speaker")
        check(rightOnly[1][i] == R[i] && rightOnly[0][i] == 0, "R6 right-only must silence the left speaker")
    }
    let pol = run([.polarity(left: true, right: false)])
    check(pol[0][100] == -L[100] && pol[1][100] == R[100], "R6 polarity")
    let g = run([.outputGainDB(-6.0206)], block: 256)
    check(abs(g[0][9000] / L[9000] - 0.5) < 0.002, "R6 output gain -6 dB: ratio \(g[0][9000] / L[9000])")
    check(abs(g[0][3] / L[3]) > 0.9, "R6 gain should ramp from unity")
    // crossover through renderer: LPF 1k cuts 8 kHz, HPF 1k cuts 125 Hz
    let hi = render(makeRenderer([.crossover(hpf: 1000, lpf: 20000, hpfActive: true, lpfActive: false), .crossoverBypassed(false)]), [sine(125, sr: 48000, frames: 48000), sine(125, sr: 48000, frames: 48000)], block: 480)
    check(rmsDB(hi[0][24000...]) < -75, "R6 HPF wiring: \(rmsDB(hi[0][24000...]))")
    let lo = render(makeRenderer([.crossover(hpf: 20, lpf: 1000, hpfActive: false, lpfActive: true), .crossoverBypassed(false)]), [sine(8000, sr: 48000, frames: 48000), sine(8000, sr: 48000, frames: 48000)], block: 480)
    check(rmsDB(lo[0][24000...]) < -75, "R6 LPF wiring: \(rmsDB(lo[0][24000...]))")
    let both = render(makeRenderer([.crossover(hpf: 200, lpf: 4000, hpfActive: true, lpfActive: true), .crossoverBypassed(false)]), [sine(1000, sr: 48000, frames: 48000), sine(1000, sr: 48000, frames: 48000)], block: 480)
    check(abs(rmsDB(both[0][24000...]) - rmsDB(sine(1000, sr: 48000, frames: 48000)[24000...])) < 0.5, "R6 band-pass passband")
    // graphic EQ via commands, per channel
    let eqr = render(makeRenderer([.graphicBypassed(false), .graphicLinked(false), .graphicGain(index: bandIndex(1000), gainDB: 12, channel: .right)]), [sine(1000, sr: 48000, frames: 48000), sine(1000, sr: 48000, frames: 48000)], block: 480)
    let ref = sine(1000, sr: 48000, frames: 48000)
    check(abs(gainDB(ref, eqr[0], skip: 24000)) < 0.05 && abs(gainDB(ref, eqr[1], skip: 24000) - 12) < 0.6, "R6 per-channel EQ through renderer")
    // bypass flag really bypasses
    let byp = render(makeRenderer([.graphicGain(index: 5, gainDB: 12, channel: .left), .graphicBypassed(true)]), [ref, ref], block: 480)
    check(maxDiff(ref, byp[0]) == 0, "R6 bypassed EQ changed signal")
}
func round7() { // block-size independence
    let sr = 48000.0
    var noise = [Float](); for _ in 0..<24000 { noise.append(Float(rnd() * 0.5 - 0.25)) }
    let cmds: [DSPCommand] = [.graphicBypassed(false), .graphicLinked(false), .graphicGain(index: 8, gainDB: 7, channel: .left), .graphicGain(index: 20, gainDB: -5, channel: .right),
        .paramBypassed(false), .paramBand(index: 1, frequency: 400, gainDB: 4, q: 1.2, right: false), .crossover(hpf: 80, lpf: 12000, hpfActive: true, lpfActive: true), .crossoverBypassed(false), .listenMode(0)]
    let ref = render(makeRenderer(sr: sr, cmds), [noise, noise.reversed()], block: 4096)
    for block in [1, 7, 64, 513, 2048] {
        let out = render(makeRenderer(sr: sr, cmds), [noise, noise.reversed()], block: block)
        check(maxDiff(ref[0], out[0]) < 1e-5 && maxDiff(ref[1], out[1]) < 1e-5, "R7 block \(block) differs by \(maxDiff(ref[0], out[0]))")
    }
}
func round8() { // presets vs APK JavaScript
    let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath + "/ref_presets.json")
    guard let data = try? Data(contentsOf: url),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: [String: [Double]]] else { check(false, "R8 cannot read reference"); return }
    check(FactoryPresets.names.count == 100, "R8 preset count \(FactoryPresets.names.count)")
    var strongCount = 0
    for name in FactoryPresets.names {
        for (mode, strong) in [("strong", true), ("original", false)] {
            guard let want = obj[mode]?[name], let got = FactoryPresets.gains(for: name, strong: strong) else { check(false, "R8 missing \(name)"); continue }
            check(got == want, "R8 \(mode) \(name) differs from APK: \(zip(got, want).enumerated().first { $0.element.0 != $0.element.1 }.map { "band \($0.offset) \($0.element.0) vs \($0.element.1)" } ?? "")")
        }
        if FactoryPresets.hasStrongVariant(name) { strongCount += 1 }
    }
    check(strongCount == 28, "R8 strong variants \(strongCount)")
}
func round9() { // sample-rate change and odd formats
    for sr in [8000.0, 22050, 44100, 48000, 88200, 96000, 192000] {
        let r = makeRenderer(sr: sr, [.graphicBypassed(false), .graphicLinked(false), .graphicGain(index: bandIndex(1000), gainDB: 10, channel: .left)])
        let x = sine(1000, sr: sr, frames: Int(sr))
        let y = render(r, [x, x], block: 512)
        let g = gainDB(x, y[0], skip: Int(sr) / 2)
        check(abs(g - 10) < 0.7, "R9 sr=\(sr) gain \(g)")
        check(!y[0].contains { !$0.isFinite }, "R9 sr=\(sr) NaN")
    }
    // change rate mid-session
    let r = makeRenderer(sr: 44100, [.graphicBypassed(false), .graphicLinked(false), .graphicGain(index: bandIndex(1000), gainDB: 10, channel: .left), .graphicGain(index: 30, gainDB: 5, channel: .left)])
    settle(r); r.prepare(sampleRate: 48000, maximumFrames: 4096)
    let x = sine(1000, sr: 48000, frames: 48000); let y = render(r, [x, x], block: 512)
    check(abs(gainDB(x, y[0], skip: 24000) - 10) < 0.7, "R9 gain lost after prepare(48000)")
    // tiny and huge block, mono interleaved-like
    let t = render(makeRenderer(), [[0.1]], block: 1); check(t[0].count == 1 && t[0][0] == 0.1, "R9 1-frame mono")
    let big = Bufs(channels: 2, frames: 8192); r.process(big.list, frameCount: 8192)  // beyond capacity: must not crash
    check(true, "")
    // more than two channels: extra channels untouched
    let six = (0..<6).map { _ in sine(500, sr: 48000, frames: 960) }
    let o6 = render(makeRenderer([.graphicBypassed(false)]), six, block: 480)
    check(maxDiff(six[4], o6[4]) == 0, "R9 channels >2 must pass through")
}
func round10() { // stability, clicks, threads
    // random parameter storm on noise
    let r = makeRenderer(sr: 48000, [.graphicBypassed(false), .paramBypassed(false), .crossoverBypassed(false)])
    var worst: Float = 0; var bad = false
    for _ in 0..<2000 {
        for _ in 0..<5 {
            switch Int(rnd() * 6) {
            case 0: mb.post(.graphicGain(index: Int(rnd() * 31), gainDB: Float(rnd() * 24 - 12), channel: rnd() < 0.5 ? .left : .right))
            case 1: mb.post(.graphicLinked(rnd() < 0.5))
            case 2: mb.post(.paramBand(index: Int(rnd() * 4), frequency: Float(20 + rnd() * 19980), gainDB: Float(rnd() * 24 - 12), q: Float(0.1 + rnd() * 4.9), right: rnd() < 0.5))
            case 3: mb.post(.crossover(hpf: Float(20 + rnd() * 1980), lpf: Float(1000 + rnd() * 19000), hpfActive: rnd() < 0.7, lpfActive: rnd() < 0.7))
            case 4: mb.post(.outputGainDB(Float(rnd() * 24 - 18)))
            default: mb.post(.listenMode(Int(rnd() * 5)))
            }
        }
        let l = (0..<256).map { _ in Float(rnd() * 0.6 - 0.3) }, rr = (0..<256).map { _ in Float(rnd() * 0.6 - 0.3) }
        let o = render(r, [l, rr], block: 256)
        for v in o[0] + o[1] { if !v.isFinite { bad = true }; worst = max(worst, abs(v)) }
    }
    check(!bad, "R10 NaN/Inf during parameter storm")
    check(worst < 200, "R10 output blew up: \(worst)")
    // slider drag must not click
    let sr = 48000.0, x = sine(1000, sr: sr, frames: 48000 * 2)
    let rr = makeRenderer(cmds: [.graphicBypassed(false), .graphicLinked(true)])
    var out = [Float]()
    for step in 0..<(x.count / 256) {
        mb.post(.graphicGain(index: bandIndex(1000), gainDB: Float(min(12, Double(step) * 0.2)), channel: .left))
        out.append(contentsOf: render(rr, [Array(x[step * 256..<(step + 1) * 256]), Array(x[step * 256..<(step + 1) * 256])], block: 256)[0])
    }
    var maxJump: Float = 0; for i in 1..<out.count { maxJump = max(maxJump, abs(out[i] - out[i - 1])) }
    let peak = out.map { abs($0) }.max()!
    let bound = peak * Float(2 * Double.pi * 1000 / sr) * 1.25
    check(maxJump < bound, "R10 click while dragging: jump \(maxJump) > bound \(bound)")
    // threads: post from another thread while rendering
    let rt = makeRenderer(cmds: [.graphicBypassed(false)])
    var stop = false; let lock = NSLock()
    let t = Thread { var i = 0; while true { lock.lock(); let s = stop; lock.unlock(); if s { break }; mb.post(.graphicGain(index: i % 31, gainDB: Float(i % 13) - 6, channel: .left)); i += 1; if i % 50 == 0 { usleep(100) } } }
    t.start()
    var nan = false
    for _ in 0..<3000 { let o = render(rt, [sine(300, sr: 48000, frames: 128), sine(300, sr: 48000, frames: 128)], block: 128); if o[0].contains(where: { !$0.isFinite }) { nan = true } }
    lock.lock(); stop = true; lock.unlock()
    check(!nan, "R10 NaN under concurrent posting")
}
func makeRenderer(cmds: [DSPCommand]) -> StereoDSPRenderer { makeRenderer(sr: 48000, cmds) }

func round11() { // preset validation + backward compatible decoding
    func scene(_ edit: (inout [String: Any]) -> Void = { _ in }) -> EQScene {
        var d: [String: Any] = ["gains": Array(repeating: 0.0, count: 31), "masterGain": 0.0, "trimGain": 0.0, "eqEnabled": true, "paramEnabled": true,
            "paramFrequency": [100.0, 500, 2500, 8000], "paramGain": [0.0, 0, 0, 0], "paramQ": [1.0, 1, 1, 1], "crossoverEnabled": false, "hpf": 20.0, "lpf": 20000.0,
            "dynamicsEnabled": false, "dynamicsThreshold": -18.0, "dynamicsHeadroom": 2.0]
        edit(&d)
        return try! JSONDecoder().decode(EQScene.self, from: JSONSerialization.data(withJSONObject: d))
    }
    // old saved scene (no L/R fields) still decodes
    let old = scene()
    check(old.rightGains == nil && old.eqLinked == nil && old.paramLinked == nil, "R11 old scene decode")
    let good = EQPreset(name: " Test ", gains: Array(repeating: 3.0, count: 31), masterGain: 1, scene: old)
    check(PresetSharing.sanitized(good)?.name == "Test", "R11 name trimmed")
    check(PresetSharing.sanitized(EQPreset(name: "", gains: Array(repeating: 0, count: 31), masterGain: 0)) == nil, "R11 empty name must be rejected")
    check(PresetSharing.sanitized(EQPreset(name: "x", gains: Array(repeating: 0, count: 7), masterGain: 0)) == nil, "R11 wrong gain count must be rejected")
    check(PresetSharing.sanitized(EQPreset(name: "x", gains: Array(repeating: 0, count: 31) + [], masterGain: .nan)) == nil, "R11 NaN master must be rejected")
    var bad = Array(repeating: 0.0, count: 31); bad[3] = .infinity
    check(PresetSharing.sanitized(EQPreset(name: "x", gains: bad, masterGain: 0)) == nil, "R11 infinite gain must be rejected")
    let wide = PresetSharing.sanitized(EQPreset(name: "x", gains: Array(repeating: 99.0, count: 31), masterGain: -99))!
    check(wide.gains.allSatisfy { $0 == 12 } && wide.masterGain == -24, "R11 clamping")
    check(PresetSharing.sanitized(EQPreset(name: "x", gains: Array(repeating: 0, count: 31), masterGain: 0, scene: scene { $0["paramGain"] = [1.0, 2.0] })) == nil, "R11 short param array must be rejected")
    check(PresetSharing.sanitized(EQPreset(name: "x", gains: Array(repeating: 0, count: 31), masterGain: 0, scene: scene { $0["rightGains"] = [1.0, 2.0] })) == nil, "R11 short right gains must be rejected")
    check(PresetSharing.sanitized(EQPreset(name: "x", gains: Array(repeating: 0, count: 31), masterGain: 0, scene: scene { $0["paramRightGain"] = [1.0, 2.0, 3.0, 4.0] })) == nil, "R11 partial right param set must be rejected")
    let full = scene { $0["paramRightFrequency"] = [200.0, 600, 3000, 9000]; $0["paramRightGain"] = [1.0, 2, 3, 4]; $0["paramRightQ"] = [9.0, 1, 1, 0.01]; $0["paramLinked"] = false; $0["rightGains"] = Array(repeating: 20.0, count: 31) }
    let cleaned = PresetSharing.sanitized(EQPreset(name: "x", gains: Array(repeating: 0, count: 31), masterGain: 0, scene: full))!.scene!
    check(cleaned.paramRightQ == [5.0, 1, 1, 0.1] && cleaned.rightGains!.allSatisfy { $0 == 12 } && cleaned.paramLinked == false, "R11 right-channel clamping/keeping")
    // round trip through JSON keeps L/R data
    let data = try! JSONEncoder().encode(EQPreset(name: "rt", gains: Array(repeating: 1, count: 31), masterGain: 0, scene: cleaned))
    let back = try! JSONDecoder().decode(EQPreset.self, from: data)
    check(back.scene?.paramRightGain == [1.0, 2, 3, 4], "R11 JSON round trip")
}

func round12() { // SOLO / MUTE monitor filters
    func levelAt(_ f: Double, sr: Double = 48000, solo: Float = 0, mask: UInt32 = 0, width: Int = 1) -> Double {
        var m = MonitorFilterDSP(sampleRate: Float(sr)); m.configure(soloFrequency: solo, muteMask: mask, width: width)
        let x = sine(f, sr: sr, frames: Int(sr)); var buf = interleave(x, x)
        buf.withUnsafeMutableBufferPointer { m.processInterleaved($0, frameCount: x.count, channelCount: 2) }
        return gainDB(x, channel(buf, 0), skip: Int(sr) / 2)
    }
    func bit(_ f: Float) -> UInt32 { UInt32(1) << UInt32(bandIndex(f)) }
    check(abs(levelAt(1000, solo: 1000)) < 0.5, "R12 solo centre should pass: \(levelAt(1000, solo: 1000))")
    check(levelAt(125, solo: 1000) < -40 && levelAt(8000, solo: 1000) < -40, "R12 solo must reject far frequencies")
    let one = levelAt(1250, solo: 1000, width: 1), narrow = levelAt(1250, solo: 1000, width: 0), wide = levelAt(1250, solo: 1000, width: 2)
    check(narrow < one && one < wide, "R12 width order narrow<normal<wide: \(narrow) \(one) \(wide)")
    for f in [31.5, 100, 1000, 4000, 12500] {
        check(levelAt(f, mask: bit(Float(f))) < -40, "R12 mute \(f) Hz not deep enough: \(levelAt(f, mask: bit(Float(f))))")
    }
    check(abs(levelAt(125, mask: bit(1000))) < 0.3 && abs(levelAt(8000, mask: bit(1000))) < 0.3, "R12 mute leaks into far frequencies")
    let multi = bit(250) | bit(1000) | bit(4000)
    check(levelAt(250, mask: multi) < -40 && levelAt(1000, mask: multi) < -40 && levelAt(4000, mask: multi) < -40, "R12 multiple mutes")
    check(levelAt(500, mask: multi) > -3 && levelAt(2000, mask: multi) > -3, "R12 between mutes still passes: \(levelAt(500, mask: multi)) \(levelAt(2000, mask: multi))")
    check(levelAt(1000, solo: 1000, mask: bit(1000)) < -60, "R12 solo of a muted band must be silent")
    check(abs(levelAt(1000, sr: 44100, solo: 1000)) < 0.5 && abs(levelAt(1000, sr: 96000, solo: 1000)) < 0.5, "R12 sample rates")
    // 20 kHz band at 44.1 kHz is above the safe limit: ignored, not NaN
    check(abs(levelAt(1000, sr: 44100, mask: bit(20000))) < 0.1, "R12 band above limit must be ignored")
    // SOLO makeup gain: a quiet tone is lifted by the boost, and loud input can never exceed full scale
    do {
        var mon = MonitorFilterDSP(sampleRate: 48000); mon.configure(soloFrequency: 1000, muteMask: 0, width: 1, soloGainDB: 12)
        let x = sine(1000, sr: 48000, frames: 48000, amp: 0.05); var buf = interleave(x, x)
        buf.withUnsafeMutableBufferPointer { mon.processInterleaved($0, frameCount: x.count, channelCount: 2) }
        let g = gainDB(x, channel(buf, 0), skip: 24000)
        check(abs(g - 12) < 0.8, "R12 solo boost +12 dB expected, got \(g)")
        var loud = MonitorFilterDSP(sampleRate: 48000); loud.configure(soloFrequency: 1000, muteMask: 0, width: 1, soloGainDB: 24)
        let y = sine(1000, sr: 48000, frames: 48000, amp: 1.0); var lb = interleave(y, y)
        lb.withUnsafeMutableBufferPointer { loud.processInterleaved($0, frameCount: y.count, channelCount: 2) }
        check(lb.allSatisfy { $0.isFinite && abs($0) <= 1.0 }, "R12 boosted solo must stay within full scale")
        check(lb[40000...].map { abs($0) }.max()! > 0.9, "R12 boosted solo should be loud")
        // boost only applies to solo, never to mute-only listening
        var mo = MonitorFilterDSP(sampleRate: 48000); mo.configure(soloFrequency: 0, muteMask: UInt32(1) << UInt32(bandIndex(4000)), width: 1, soloGainDB: 24)
        let z = sine(500, sr: 48000, frames: 48000, amp: 0.1); var zb = interleave(z, z)
        zb.withUnsafeMutableBufferPointer { mo.processInterleaved($0, frameCount: z.count, channelCount: 2) }
        check(abs(gainDB(z, channel(zb, 0), skip: 24000)) < 0.3, "R12 boost must not affect mute-only mode")
    }
    // through the renderer: command applies, clearing restores bit-exact pass-through
    let x = sine(1000, sr: 48000, frames: 48000)
    let r = makeRenderer(sr: 48000, [.monitor(solo: 8000, muteMask: 0, width: 1)])
    let y = render(r, [x, x], block: 480)
    check(rmsDB(y[0][24000...]) < -40, "R12 renderer solo 8k should remove 1k")
    mb.post(.monitor(solo: 0, muteMask: 0, width: 1))
    let y2 = render(r, [x, x], block: 480)
    check(maxDiff(x, y2[0]) < 1e-6 || rmsDB(y2[0][40000...]) - rmsDB(x[40000...]) > -0.2, "R12 clearing monitor restores signal")
    check(maxDiff(Array(x[40000...]), Array(y2[0][40000...])) == 0, "R12 inactive monitor must be bit-exact")
    // block independence and stability with random toggling
    var noise = [Float](); for _ in 0..<24000 { noise.append(Float(rnd() * 0.5 - 0.25)) }
    let cmd: [DSPCommand] = [.monitor(solo: 630, muteMask: bit(200) | bit(3150), width: 0)]
    let ref = render(makeRenderer(sr: 48000, cmd), [noise, noise], block: 4096)
    for block in [1, 31, 480, 2048] {
        let o = render(makeRenderer(sr: 48000, cmd), [noise, noise], block: block)
        check(maxDiff(ref[0], o[0]) < 1e-5, "R12 block \(block) differs")
    }
    let rs = makeRenderer(sr: 48000); var bad = false
    for _ in 0..<1500 {
        mb.post(.monitor(solo: rnd() < 0.5 ? 0 : freqs[Int(rnd() * 31)], muteMask: UInt32(truncatingIfNeeded: Int(rnd() * 4_000_000_000)), width: Int(rnd() * 3)))
        let l = (0..<256).map { _ in Float(rnd() * 0.6 - 0.3) }
        let o = render(rs, [l, l], block: 256)
        if o[0].contains(where: { !$0.isFinite || abs($0) > 20 }) { bad = true }
    }
    check(!bad, "R12 NaN or blow-up while toggling monitor filters")
}

func round13() { // spectrum analysis helpers
    let high = SpectrumAnalysis.highFrequency(sampleRate: 48000)
    check(abs(high - 22800) < 1, "R13 analyzer top frequency \(high)")
    check(abs(SpectrumAnalysis.frequency(ofBin: 0, count: 64, high: high) - 25) < 1e-9, "R13 first bin is 25 Hz")
    check(abs(SpectrumAnalysis.frequency(ofBin: 63, count: 64, high: high) - high) < 1e-6, "R13 last bin is the top")
    for f in [31.5, 100.0, 1000, 5000, 16000] {
        let bin = SpectrumAnalysis.bin(forFrequency: f, count: 64, high: high)
        let back = SpectrumAnalysis.frequency(ofBin: bin, count: 64, high: high)
        check(abs(log(back / f)) < 0.07, "R13 bin round trip \(f) -> \(back)")
    }
    check(abs(SpectrumAnalysis.position(of: 25, high: high)) < 1e-9 && abs(SpectrumAnalysis.position(of: high, high: high) - 1) < 1e-9, "R13 position ends")
    check(SpectrumAnalysis.zone(for: 40).english == "SUB-BASS" && SpectrumAnalysis.zone(for: 120).english == "BASS" && SpectrumAnalysis.zone(for: 1000).english == "MID" && SpectrumAnalysis.zone(for: 8000).english == "AIR", "R13 zones")
    check(StereoEQDSP.standard31Frequencies[SpectrumAnalysis.nearestBand(to: 1100, in: StereoEQDSP.standard31Frequencies)] == 1000, "R13 nearest band")
    // peak finder
    var v = [Double](repeating: -90, count: 64); v[40] = -20
    let p = SpectrumAnalysis.peak(of: v, high: high)!
    check(abs(p.frequency - SpectrumAnalysis.frequency(ofBin: 40, count: 64, high: high)) < 1e-9 && p.level == -20, "R13 peak")
    check(SpectrumAnalysis.peak(of: [Double](repeating: -90, count: 64), high: high) == nil, "R13 silence has no peak")
    // differences: +6 dB boost around bins 30...34 and -8 dB cut around bins 10...12
    var pre = [Double](repeating: -40, count: 64), post = pre
    for i in 30...34 { post[i] = pre[i] + 6 }
    for i in 10...12 { post[i] = pre[i] - 8 }
    post[50] = pre[50] + 5   // a single bin only: must be ignored
    let d = SpectrumAnalysis.differences(pre: pre, post: post, high: high)
    check(d.count == 2, "R13 expected 2 regions, got \(d.count)")
    check(d.first?.peakDifference == -8 && d.last?.peakDifference == 6, "R13 sorted by size: \(d.map { $0.peakDifference })")
    check(d.last.map { abs($0.startFrequency - SpectrumAnalysis.frequency(ofBin: 30, count: 64, high: high)) < 1e-6 && abs($0.endFrequency - SpectrumAnalysis.frequency(ofBin: 34, count: 64, high: high)) < 1e-6 } ?? false, "R13 region edges")
    check(SpectrumAnalysis.differences(pre: pre, post: pre, high: high).isEmpty, "R13 identical spectra differ nowhere")
    // sign change splits into two regions
    var post2 = pre; for i in 20...22 { post2[i] = pre[i] + 5 }; for i in 23...25 { post2[i] = pre[i] - 5 }
    check(SpectrumAnalysis.differences(pre: pre, post: post2, high: high).count == 2, "R13 sign change splits regions")
    // silence below the floor is not reported
    let quiet = [Double](repeating: -90, count: 64); var quiet2 = quiet; quiet2[5] = -80
    check(SpectrumAnalysis.differences(pre: quiet, post: quiet2, high: high).isEmpty, "R13 below floor ignored")
    // smoothing: fast attack, slow release
    let s1 = SpectrumAnalysis.smoothed(previous: [-20, -50], new: [-30, -10], fall: 4)
    check(s1 == [-24, -10], "R13 smoothing \(s1)")
    var zv = [Double](repeating: -90, count: 64); zv[3] = -30; zv[25] = -20; zv[60] = -50
    let zl = SpectrumAnalysis.zoneLevels(of: zv, high: high)
    check(zl.count == 7 && zl[0].zone.english == "SUB-BASS" && zl[6].zone.english == "AIR", "R13 seven zones")
    check(zl.map { $0.level }.max() == -20 && zl.first(where: { $0.level == -20 })?.zone.english == SpectrumAnalysis.zone(for: SpectrumAnalysis.frequency(ofBin: 25, count: 64, high: high)).english, "R13 zone maxima")
    check(SpectrumAnalysis.ledLevel(-75) == 0 && SpectrumAnalysis.ledLevel(-5) == 1 && abs(SpectrumAnalysis.ledLevel(-40) - 0.5) < 1e-9, "R13 LED mapping")
}

func round14() { // slider math
    // log slider: equal steps of position give equal ratios of frequency
    var ratios: [Double] = []
    var previous = SliderMath.value(for: 0, lower: 20, upper: 20000, logarithmic: true)
    check(previous == 20, "R14 log slider starts at the lower bound")
    for step in 1...10 {
        let v = SliderMath.value(for: Double(step) / 10, lower: 20, upper: 20000, logarithmic: true)
        ratios.append(v / previous); previous = v
    }
    check(abs(previous - 20000) < 1, "R14 log slider ends at the upper bound: \(previous)")
    check((ratios.max()! - ratios.min()!) < 0.05 * ratios.min()!, "R14 equal steps give equal ratios: \(ratios)")
    // the old linear slider: first 10 % of 20...20000 Hz jumps to ~2000 Hz, the log one only to ~32 Hz
    check(SliderMath.value(for: 0.1, lower: 20, upper: 20000, logarithmic: false) > 1900, "R14 linear is too fast at the low end")
    check(SliderMath.value(for: 0.1, lower: 20, upper: 20000, logarithmic: true) < 40, "R14 log is gentle at the low end")
    // round trip
    for f in [25.0, 100, 440, 1000, 4000, 12000, 19999] {
        let p = SliderMath.fraction(of: f, lower: 20, upper: 20000, logarithmic: true)
        let back = SliderMath.value(for: p, lower: 20, upper: 20000, logarithmic: true)
        check(abs(log(back / f)) < 0.006, "R14 round trip \(f) -> \(back)")
    }
    check(SliderMath.rounded(1234.5, logarithmic: true, span: 0) == 1230, "R14 three significant digits")
    check(abs(SliderMath.rounded(3.14159, logarithmic: false, span: 6) - 3.14) < 1e-9, "R14 fine step")
    check(abs(SliderMath.rounded(7.349, logarithmic: false, span: 24) - 7.3) < 1e-9, "R14 coarse step")
    check(SliderMath.value(for: -3, lower: -12, upper: 12, logarithmic: false) == -12 && SliderMath.value(for: 5, lower: -12, upper: 12, logarithmic: false) == 12, "R14 clamping")
    check(SliderMath.fraction(of: 0, lower: -12, upper: 12, logarithmic: false) == 0.5, "R14 centre of a dB slider")
}

// ---------- run ----------
let runSeed = UInt64(CommandLine.arguments.dropFirst().first ?? "1") ?? 1
seed = runSeed
let rounds: [(String, () -> Void)] = [("1 pass-through", round1), ("2 graphic EQ gain", round2), ("3 L/R link logic", round3), ("4 parametric", round4), ("5 LR4 crossover", round5),
    ("6 renderer wiring", round6), ("7 block size", round7), ("8 100 presets vs APK JS", round8), ("9 sample rates/formats", round9), ("10 stability/clicks/threads", round10), ("11 preset validation", round11), ("12 solo/mute monitor", round12), ("13 spectrum analysis", round13), ("14 slider math", round14)]
for (name, fn) in rounds {
    let before = failures.count
    fn()
    let f = failures.count - before
    print("round \(name): \(f == 0 ? "PASS" : "FAIL (\(f))")")
}
print("checks=\(checks) failures=\(failures.count) seed=\(runSeed)")
for f in failures.prefix(25) { print("  ✗ \(f)") }
exit(failures.isEmpty ? 0 : 1)
