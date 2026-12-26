import Foundation

/// Which analyzer views are on screen. The audio tap only does the work somebody is looking at,
/// which keeps CPU and battery use low.
final class MeterDemand: @unchecked Sendable {
    private let lock = NSLock()
    private var counts = [Int](repeating: 0, count: 8)
    private var appActive = true

    struct Snapshot {
        var active: Bool
        var post: Bool
        var stereo: Bool
        var pre: Bool
    }

    func add(_ index: Int) { lock.lock(); counts[index] += 1; lock.unlock() }
    func remove(_ index: Int) { lock.lock(); counts[index] = max(0, counts[index] - 1); lock.unlock() }
    func setActive(_ value: Bool) { lock.lock(); appActive = value; lock.unlock() }

    func snapshot() -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        // indices: 0 output, 1 left, 2 right, 3 pre, 4 average, 5 peak hold, 6 pre/post difference
        let post = counts[0] + counts[1] + counts[2] + counts[4] + counts[5] + counts[6] > 0
        return Snapshot(active: appActive, post: post, stereo: counts[1] + counts[2] > 0, pre: counts[3] + counts[6] > 0)
    }
}

/// Settings the audio tap reads (update rate, visual delay). Thread safe.
final class MeterConfig: @unchecked Sendable {
    private let lock = NSLock()
    private var rate = 15.0
    private var delay = 0.0

    var rateHz: Double {
        get { lock.lock(); defer { lock.unlock() }; return rate }
        set { lock.lock(); rate = max(2, min(30, newValue)); lock.unlock() }
    }

    var visualDelayMs: Double {
        get { lock.lock(); defer { lock.unlock() }; return delay }
        set { lock.lock(); delay = max(0, min(1000, newValue)); lock.unlock() }
    }
}

final class AudioMeterThrottle: @unchecked Sendable {
    private let lock = NSLock()
    private var minimumInterval: TimeInterval
    private var lastUpdate: TimeInterval = 0

    init(maximumUpdatesPerSecond: Double) {
        minimumInterval = 1.0 / max(1, maximumUpdatesPerSecond)
    }

    func setRate(_ updatesPerSecond: Double) {
        lock.lock()
        minimumInterval = 1.0 / max(1, updatesPerSecond)
        lock.unlock()
    }

    func shouldProcess(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard now - lastUpdate >= minimumInterval else { return false }
        lastUpdate = now
        return true
    }
}

/// Last 8192 samples of one channel. The tap delivers small buffers (about 2048 frames) and the FFT
/// always runs on a full window, so the display updates about every 50 ms instead of every 190 ms.
final class RollingWindow: @unchecked Sendable {
    static let size = 8192
    private var data = [Float](repeating: 0, count: RollingWindow.size)

    func append(_ pointer: UnsafePointer<Float>, count: Int) {
        let n = RollingWindow.size
        if count >= n {
            data = Array(UnsafeBufferPointer(start: pointer + (count - n), count: n))
            return
        }
        data.removeFirst(count)
        data.append(contentsOf: UnsafeBufferPointer(start: pointer, count: count))
    }

    func withSamples<R>(_ body: (UnsafePointer<Float>) -> R) -> R {
        data.withUnsafeBufferPointer { body($0.baseAddress!) }
    }
}

final class MeterTapState: @unchecked Sendable {
    let left = RollingWindow()
    let right = RollingWindow()
    let throttle = AudioMeterThrottle(maximumUpdatesPerSecond: 15)
    private let lock = NSLock()
    private var peak: Float = 0

    func notePeak(_ value: Float) {
        lock.lock()
        peak = max(peak, value)
        lock.unlock()
    }

    func takePeak() -> Float {
        lock.lock()
        defer { lock.unlock() }
        let value = peak
        peak = 0
        return value
    }
}

/// One update for the UI. Missing parts were not needed by any visible view.
struct MeterFrame: Sendable {
    var rms: Double?
    var peak: Double?
    var correlation: Double?
    var bins: [Double]?
    var left: [Double]?
    var right: [Double]?
    var pre: [Double]?
    var sampleRate: Double
}
