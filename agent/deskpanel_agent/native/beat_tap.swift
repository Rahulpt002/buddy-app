// beat_tap: finds the beat of whatever Spotify / Apple Music is playing on this Mac, for the desk
// cat's dancing (topic `media.beat`). Started by the DeskPanel agent; prints JSON lines:
//
//   {"t":"beat","bpm":123.4,"anchor_ms":1764580000123,"conf":0.62,"level":0.41}   about twice a second
//   {"t":"silent","why":"no player"|"quiet"}
//   {"t":"error","message":"..."}
//
// How: a CoreAudio process tap (macOS 14.2+) on the player's own processes, so only the music is
// heard (not notifications or calls), mixed to mono. Onsets come from spectral flux (how much the
// spectrum jumps up between 1024-sample frames); the tempo from the autocorrelation of the last 8 s
// of onsets with a gentle preference for ~120 BPM; the beat positions from the comb of that period
// that lines up best with the onsets. Nothing is recorded or sent anywhere: the samples live in
// memory for 8 s and only these numbers leave the process.
//
// Needs macOS's audio recording permission for the app that runs the agent (Remote Trackpad), which
// asks once (NSAudioCaptureUsageDescription). Without it the tap hears silence.
//
// Test mode: `beat_tap --wav file.wav` analyses a file and prints {"bpm":..,"conf":..}.

import Accelerate
import AVFoundation
import CoreAudio
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)

func emit(_ obj: [String: Any]) {
    guard let d = try? JSONSerialization.data(withJSONObject: obj), let s = String(data: d, encoding: .utf8) else { return }
    print(s)
}

func wallMs() -> Double { Date().timeIntervalSince1970 * 1000 }

// MARK: - beat tracking

final class BeatTracker {
    let sr: Double
    let n = 1024, hop = 512
    let fps: Double
    private var pending: [Float] = []
    private var prevSpec: [Float]
    private var env: [Float] = []         // onset strength per frame
    private var times: [Double] = []      // wall ms of each frame's centre
    private var rmsHist: [Float] = []
    private let maxFrames: Int
    private let window: [Float]
    private let fft: vDSP.FFT<DSPSplitComplex>
    private var lastBpm: Double = 0
    private var candidate: Double = 0
    private var candidateHits = 0
    private var lowBins: Int { Int(250 / (sr / Double(n))) }

    init(sampleRate: Double) {
        sr = sampleRate
        fps = sampleRate / Double(hop)
        maxFrames = Int(fps * 8)
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false)
        fft = vDSP.FFT(log2n: vDSP_Length(log2(Double(n))), radix: .radix2, ofType: DSPSplitComplex.self)!
        prevSpec = [Float](repeating: 0, count: n / 2)
    }

    /// Mono samples; `endMs` is the wall time of the last sample.
    func feed(_ x: [Float], endMs: Double) {
        pending.append(contentsOf: x)
        var consumed = 0
        while pending.count - consumed >= n {
            let frame = Array(pending[consumed..<consumed + n])
            let samplesAfter = pending.count - (consumed + n / 2)  // after this frame's centre
            consumed += hop
            frame_(frame, atMs: endMs - Double(samplesAfter) / sr * 1000)
        }
        if consumed > 0 { pending.removeFirst(consumed) }
    }

    private func frame_(_ frame: [Float], atMs: Double) {
        var x = vDSP.multiply(frame, window)
        var re = [Float](repeating: 0, count: n / 2), im = [Float](repeating: 0, count: n / 2)
        var mag = [Float](repeating: 0, count: n / 2)
        re.withUnsafeMutableBufferPointer { rp in
            im.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                x.withUnsafeBytes { xb in
                    vDSP_ctoz(xb.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(n / 2))
                }
                fft.forward(input: split, output: &split)
                vDSP.absolute(split, result: &mag)
            }
        }
        // log-compressed magnitude, then the positive change since the last frame
        // the kick and bass count most: dancing follows the low end
        let spec = mag.map { log1p(100 * $0) }
        var flux: Float = 0
        for i in 1..<spec.count { flux += max(0, spec[i] - prevSpec[i]) * (i <= lowBins ? 4 : 1) }
        prevSpec = spec
        env.append(flux)
        times.append(atMs)
        rmsHist.append(sqrt(vDSP.meanSquare(frame)))
        if env.count > maxFrames {
            env.removeFirst(env.count - maxFrames)
            times.removeFirst(times.count - maxFrames)
            rmsHist.removeFirst(rmsHist.count - maxFrames)
        }
        x.removeAll()
    }

    /// Loudness of the last half second, 0..1 (-50 dBFS .. -10 dBFS).
    var level: Double {
        let k = min(rmsHist.count, Int(fps / 2))
        guard k > 0 else { return 0 }
        let r = Double(rmsHist.suffix(k).reduce(0, +)) / Double(k)
        return r <= 0 ? 0 : min(1, max(0, (20 * log10(r) + 50) / 40))
    }

    var quiet: Bool { level < 0.02 }

    /// (bpm, anchor wall ms of a recent beat, confidence 0..1), nil until ~4 s of sound.
    func estimate() -> (Double, Double, Double)? {
        guard env.count >= Int(fps * 4) else { return nil }
        // onset envelope minus its local mean (half a second), clipped at zero
        let w = max(1, Int(fps * 0.25))
        var e = [Double](repeating: 0, count: env.count)
        var run = 0.0
        var q: [Double] = []
        for i in 0..<env.count {
            let v = Double(env[i])
            q.append(v); run += v
            if q.count > 2 * w { run -= q.removeFirst() }
            e[i] = max(0, v - run / Double(q.count))
        }
        let mean = e.reduce(0, +) / Double(e.count)
        let z = e.map { $0 - mean }
        func ac(_ lag: Int) -> Double {
            var s = 0.0
            for i in lag..<z.count { s += z[i] * z[i - lag] }
            return s / Double(z.count - lag)
        }
        let zero = ac(0)
        guard zero > 1e-9 else { return nil }
        let lo = Int(fps * 60 / 190), hi = Int(fps * 60 / 60)
        var best = 0, bestScore = -Double.infinity
        var scores = [Int: Double]()
        for lag in lo...hi {
            let bpm = 60 * fps / Double(lag)
            let prior = exp(-0.5 * pow(log2(bpm / 120) / 0.8, 2))  // people tap around 120
            let s = ac(lag) * prior
            scores[lag] = s
            if s > bestScore { bestScore = s; best = lag }
        }
        guard best > 0 else { return nil }
        // octave check: dance at 80-165 BPM when the double / half tempo is also clearly there
        func strong(_ l: Int) -> Bool { l >= 2 && l < z.count / 2 && ac(l) >= 0.4 * ac(best) }
        while 60 * fps / Double(best) < 80, strong(best / 2) { best /= 2 }
        while 60 * fps / Double(best) > 165, strong(best * 2) { best *= 2 }
        bestScore = scores[best] ?? ac(best)
        // parabolic refinement of the period
        var period = Double(best)
        if let a = scores[best - 1], let c = scores[best + 1] {
            let d = a - 2 * bestScore + c
            if abs(d) > 1e-12 { period += 0.5 * (a - c) / d }
        }
        var bpm = 60 * fps / period
        // keep the tempo steady: small changes glide, a new tempo must show up twice
        if lastBpm > 0 {
            if abs(bpm - lastBpm) / lastBpm < 0.04 {
                bpm = lastBpm * 0.7 + bpm * 0.3
            } else if abs(bpm - candidate) / max(candidate, 1) < 0.04 {
                candidateHits += 1
                if candidateHits < 2 { bpm = lastBpm }
            } else {
                candidate = bpm; candidateHits = 1; bpm = lastBpm
            }
        }
        lastBpm = bpm
        period = 60 * fps / bpm
        // phase: the comb of beats (going back from now) that sits on the most onset energy
        let last = e.count - 1
        var bestOff = 0, bestComb = -Double.infinity
        for off in 0..<max(1, Int(period.rounded())) {
            var s = 0.0, k = 0.0
            while true {
                let idx = last - off - Int((k * period).rounded())
                if idx < 0 { break }
                s += e[idx] + 0.5 * (idx > 0 ? e[idx - 1] : 0) + 0.5 * (idx < last ? e[idx + 1] : 0)
                k += 1
            }
            if s > bestComb { bestComb = s; bestOff = off }
        }
        let anchor = times[last - bestOff]
        let conf = min(1, max(0, ac(best) / zero))
        return (bpm, anchor, conf)
    }
}

// MARK: - test mode: analyse a WAV file

let args = CommandLine.arguments
if args.count >= 3 && args[1] == "--wav" {
    do {
        let f = try AVAudioFile(forReading: URL(fileURLWithPath: args[2]))
        let fmt = f.processingFormat
        let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(f.length))!
        try f.read(into: buf)
        let ch = Int(fmt.channelCount), len = Int(buf.frameLength)
        var mono = [Float](repeating: 0, count: len)
        for c in 0..<ch { vDSP.add(mono, UnsafeBufferPointer(start: buf.floatChannelData![c], count: len), result: &mono) }
        let tr = BeatTracker(sampleRate: fmt.sampleRate)
        let chunk = 4096
        var out: (Double, Double, Double)? = nil
        var i = 0
        while i < len {
            let j = min(len, i + chunk)
            tr.feed(Array(mono[i..<j]), endMs: Double(j) / fmt.sampleRate * 1000)
            if (i / chunk) % 10 == 0 { if let e = tr.estimate() { out = e } }
            i = j
        }
        if let e = tr.estimate() { out = e }
        if let (bpm, anchor, conf) = out {
            emit(["bpm": (bpm * 10).rounded() / 10, "anchor_ms": anchor, "conf": (conf * 100).rounded() / 100, "level": tr.level])
        } else {
            emit(["error": "not enough audio"])
        }
    } catch {
        emit(["error": "\(error)"])
    }
    exit(0)
}

// MARK: - live: tap the player's processes

func prop<T>(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector, _ value: inout T) -> OSStatus {
    var addr = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size = UInt32(MemoryLayout<T>.size)
    return AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, &value)
}

func stringProp(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector) -> String? {
    var v: Unmanaged<CFString>? = nil
    guard prop(obj, sel, &v) == noErr, let s = v?.takeRetainedValue() else { return nil }
    return s as String
}

func playerProcesses(_ bundles: [String]) -> [AudioObjectID] {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                          mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return [] }
    return ids.filter { id in
        guard let b = stringProp(id, kAudioProcessPropertyBundleID) else { return false }
        return bundles.contains { b == $0 || b.hasPrefix($0 + ".") }
    }.sorted()
}

final class Tap {
    var tapID = AudioObjectID(kAudioObjectUnknown)
    var aggID = AudioObjectID(kAudioObjectUnknown)
    var procID: AudioDeviceIOProcID?
    let tracker: BeatTracker
    let queue = DispatchQueue(label: "beat.io")

    init?(processes: [AudioObjectID]) {
        let desc = CATapDescription(stereoMixdownOfProcesses: processes)
        desc.uuid = UUID()
        desc.name = "DeskPanel beat"
        desc.isPrivate = true
        desc.muteBehavior = .unmuted
        var err = AudioHardwareCreateProcessTap(desc, &tapID)
        guard err == noErr else { emit(["t": "error", "message": "tap failed (\(err))"]); return nil }
        var fmt = AudioStreamBasicDescription()
        _ = prop(tapID, kAudioTapPropertyFormat, &fmt)
        tracker = BeatTracker(sampleRate: fmt.mSampleRate > 0 ? fmt.mSampleRate : 48000)
        var outDev = AudioObjectID(kAudioObjectUnknown)
        _ = prop(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultSystemOutputDevice, &outDev)
        let outUID = stringProp(outDev, kAudioDevicePropertyDeviceUID) ?? ""
        let agg: [String: Any] = [
            kAudioAggregateDeviceNameKey: "DeskPanel beat",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: desc.uuid.uuidString]],
        ]
        err = AudioHardwareCreateAggregateDevice(agg as CFDictionary, &aggID)
        guard err == noErr else { emit(["t": "error", "message": "aggregate device failed (\(err))"]); AudioHardwareDestroyProcessTap(tapID); return nil }
        let channels = max(1, Int(fmt.mChannelsPerFrame))
        let tr = tracker
        err = AudioDeviceCreateIOProcIDWithBlock(&procID, aggID, queue) { _, input, _, _, _ in
            let abl = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard let b = abl.first, let data = b.mData else { return }
            let count = Int(b.mDataByteSize) / MemoryLayout<Float>.size
            let p = data.assumingMemoryBound(to: Float.self)
            let ch = abl.count > 1 ? 1 : channels  // non-interleaved: first buffer is one channel
            let frames = count / ch
            var mono = [Float](repeating: 0, count: frames)
            for i in 0..<frames {
                var s: Float = 0
                for c in 0..<ch { s += p[i * ch + c] }
                mono[i] = s / Float(ch)
            }
            tr.feed(mono, endMs: wallMs())
        }
        guard err == noErr, AudioDeviceStart(aggID, procID) == noErr else {
            emit(["t": "error", "message": "couldn't start listening (\(err))"])
            stop()
            return nil
        }
    }

    func stop() {
        if let p = procID { AudioDeviceStop(aggID, p); AudioDeviceDestroyIOProcID(aggID, p) }
        procID = nil
        if aggID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggID) }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        aggID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
    }
}

let bundles = (args.firstIndex(of: "--bundles").map { args[$0 + 1] } ?? "com.spotify.client,com.apple.Music")
    .split(separator: ",").map(String.init)
var tap: Tap?
var tapped: [AudioObjectID] = []
var quietSince: Double? = nil
let main = DispatchQueue(label: "beat.main")

func tick() {
    let procs = playerProcesses(bundles)
    if procs != tapped {
        tap?.stop(); tap = nil; tapped = procs
        if !procs.isEmpty { tap = Tap(processes: procs) }
    }
    guard let t = tap else { emit(["t": "silent", "why": "no player"]); return }
    let tr = t.tracker
    t.queue.sync {
        if tr.quiet {
            if quietSince == nil { quietSince = wallMs() }
            if wallMs() - quietSince! > 1500 { emit(["t": "silent", "why": "quiet"]) }
            return
        }
        quietSince = nil
        if let (bpm, anchor, conf) = tr.estimate() {
            emit(["t": "beat", "bpm": (bpm * 10).rounded() / 10, "anchor_ms": anchor.rounded(),
                  "conf": (conf * 100).rounded() / 100, "level": (tr.level * 100).rounded() / 100])
        }
    }
}

// stop cleanly when the agent goes away (stdin closes) or asks us to
signal(SIGTERM, SIG_IGN)
let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: main)
term.setEventHandler { tap?.stop(); exit(0) }
term.resume()
Thread.detachNewThread {
    while readLine() != nil {}
    main.async { tap?.stop(); exit(0) }
}
let timer = DispatchSource.makeTimerSource(queue: main)
timer.schedule(deadline: .now() + 0.5, repeating: 0.5)
timer.setEventHandler { tick() }
timer.resume()
dispatchMain()
