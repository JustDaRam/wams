import CoreAudio
import AudioToolbox
import Foundation
import os

let beatLog = Logger(subsystem: "app.tidelight.mac", category: "beat")   // numbers only, never sound or song names

/// Everything known about the sound at one instant.
struct Moment { var time = 0.0, levels = Levels(), hit = Hit(), tempo: Tempo?, sung: Sung?, voiced = false }

struct Levels { var bass: Float = 0, mid: Float = 0, high: Float = 0, pulse: Float = 0 }

/// Splits sound into three bands and spots bass hits. Nothing is stored beyond a few running numbers.
final class Analyzer {
    private let lock = NSLock()
    private var out = Levels()
    private var lastLoud = Date.distantPast
    private var lp1: Float = 0, lp2: Float = 0
    private var peak = SIMD3<Float>(repeating: 0.02)
    private var quiet: Float = 0
    private(set) var beats = 0
    private var struck = Hit()
    /// The latest drum hit and how hard it was next to this song's usual one.
    var hit: Hit { lock.withLock { struck } }
    private let tracker = BeatTracker()
    let onsets = Onsets()
    private var found: Tempo?
    var tempo: Tempo? { lock.withLock { found } }
    private var past: [Moment] = []
    /// Set before listening starts. Without it the light turns with the beat instead.
    var singing: Singing?
    /// Set when the song's own words lead the light: lifting the voice out is by far the costliest part of listening.
    var restsVoice = false
    private var follows = false, syllables: [Syllable] = [], gone = 0       // the last few seconds, and how many came before them

    /// Screens and easing take a moment to show a change, so beats are aimed this much early.
    static let lead = 0.045
    /// Recognizing a drum takes this much longer than it takes to hear one, so drums are read further ahead when there is room.
    static let spotting = 0.035

    /// What the person is hearing right now, when sound takes `delay` seconds to reach their ears.
    func heard(at now: TimeInterval, delay: Double) -> Moment {
        let shift = delay - Self.lead, wanted = now - max(0, shift)
        var m = lock.withLock { past.last { $0.time <= wanted } ?? Moment() }
        let ahead = now - max(0, shift - Self.spotting)
        m.hit = lock.withLock { past.last { $0.time <= ahead }?.hit } ?? Hit()
        m.tempo?.lastBeat += shift
        // Syllables are recognized a little after they pass, but they know when they were. With enough sound delay they show right on time.
        let voiced = m.voiced
        m.sung = lock.withLock {
            guard follows else { return nil }
            let n = syllables.lastIndex { $0.time <= wanted }.map { $0 + 1 } ?? 0
            return Sung(count: gone + n, strength: n > 0 ? syllables[n - 1].strength : 1, voiced: voiced)
        }
        return m
    }

    /// Syllables from the last few seconds.
    var recentSyllables: [Syllable] { lock.withLock { syllables } }

    var levels: Levels { lock.withLock { out } }
    var secondsSinceSound: TimeInterval { lock.withLock { Date().timeIntervalSince(lastLoud) } }

    func reset() { lock.withLock { out = Levels(); lastLoud = .distantPast; found = nil; past.removeAll(); gone += syllables.count; syllables.removeAll(); follows = false } }

    func process(count: Int, rate: Float, now: TimeInterval = ProcessInfo.processInfo.systemUptime, sample: (Int) -> Float) {
        guard count > 0, rate > 0 else { return }
        let a1 = 1 - exp(-2 * Float.pi * 150 / rate)
        let a2 = 1 - exp(-2 * Float.pi * 2200 / rate)
        var sum = SIMD3<Float>()
        var force: Float?
        var sound = [Float](); sound.reserveCapacity(count)
        for i in 0..<count {
            let x = sample(i)
            sound.append(x.isFinite ? x : 0)
            guard x.isFinite else { continue }
            lp1 += a1 * (x - lp1)
            lp2 += a2 * (x - lp2)
            let v = SIMD3(lp1, lp2 - lp1, x - lp2)
            sum += v * v
            if let r = onsets.push(x, rate: rate, at: now - Double(count - 1 - i) / Double(rate)) {
                tracker.push(rise: r.rise, low: r.low, at: r.time)
                if let h = r.hit { force = h; beats += 1 }
            }
        }
        let rms = (sum / Float(count)).squareRoot()
        let dt = Float(count) / rate

        // Auto-gain: each band is measured against its own recent peak, so quiet songs still move.
        peak = pointwiseMax(peak * exp(-dt / 8), pointwiseMax(rms, SIMD3(repeating: 0.004)))
        let n = rms / peak

        let hit = force != nil

        var fresh: [Syllable] = []
        let (rests, silent) = lock.withLock { (restsVoice, rms.max() <= 0.0008 && Date().timeIntervalSince(lastLoud) > 2.5) }
        if rests { if follows { singing?.reset() } } else if !silent, let s = singing {
            if let f = s.listen(sound, now: now) { fresh = f } else { singing = nil; NSLog("Wams: voice isolation stopped, turning with the beat") }
        }

        lock.withLock {
            if rms.max() > 0.0008 { lastLoud = Date(); quiet = 0 } else { quiet += dt }
            if quiet > 2 { tracker.reset(); onsets.reset(); singing?.reset(); quiet = 0 }          // next song starts fresh
            found = tracker.tempo
            let fall = exp(-dt / 0.18)
            out.bass = max(n.x, out.bass * fall)
            out.mid = max(n.y, out.mid * fall)
            out.high = max(n.z, out.high * fall)
            out.pulse = hit ? 1 : out.pulse * exp(-dt / 0.22)
            if hit { struck.count += 1; struck.strength = Double(force ?? 1) }
            follows = singing != nil && !rests
            syllables += fresh
            while let s = syllables.first, now - s.time > 6 { syllables.removeFirst(); gone += 1 }
            past.append(Moment(time: now, levels: out, hit: struck, tempo: found, voiced: singing?.voiced ?? false))
            if past.count > 1200 || (past.first.map { now - $0.time > 5 } ?? false) { past.removeFirst(min(64, past.count - 1)) }
        }
    }
}

/// Reads the sound Spotify and Music are playing through a Core Audio tap, and no other app's. Never uses the microphone.
final class SystemAudio {
    let analyzer = Analyzer()
    private(set) var error: String?
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "tidelight.audio", qos: .userInteractive)
    // Opening the tap blocks until the person answers macOS's permission question,
    // so all of it happens here and never on the main thread.
    private let control = DispatchQueue(label: "tidelight.control")
    private var attempt = 0
    private var wanted = false, watching = false, heard: [AudioObjectID] = []       // used on `control` only
    /// False while neither Spotify nor Music is open. There is nothing to listen to then.
    private(set) var hasMusic = false
    private(set) var active = false       // asked to listen, maybe still waiting
    private(set) var running = false      // really listening
    var onChange: () -> Void = {}

    func start() {
        guard !active else { return }
        active = true; error = nil; attempt += 1
        let mine = attempt
        control.async {
            self.wanted = true; self.watch()
            let problem = self.open()
            if problem != nil { self.wanted = false }
            DispatchQueue.main.async {
                guard mine == self.attempt else { return }
                self.error = problem
                self.running = problem == nil
                self.active = self.running
                self.onChange()
            }
        }
    }

    func stop() {
        guard active else { return }
        attempt += 1
        active = false; running = false
        control.async { self.wanted = false; self.close() }
    }

    /// Returns what went wrong, or nil when listening.
    private func open() -> String? {
        heard = Self.music()
        let any = !heard.isEmpty
        DispatchQueue.main.async { self.hasMusic = any }
        beatLog.notice("listening to \(self.heard.count, privacy: .public) music apps")
        guard any else { return nil }
        let desc = CATapDescription(stereoMixdownOfProcesses: heard)
        desc.name = "Wams"
        desc.isPrivate = true
        desc.muteBehavior = .unmuted
        if let e = check(AudioHardwareCreateProcessTap(desc, &tap), "open system audio") { return e }

        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        if let e = check(AudioObjectGetPropertyData(tap, &addr, 0, nil, &size, &format), "read the audio format") { return e }
        guard format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32 else {
            return check(kAudioHardwareUnsupportedOperationError, "use this audio format")
        }

        // The device holds only the tap, with no input hardware, so a mic can never be part of it.
        let config: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Wams",
            kAudioAggregateDeviceUIDKey: "tidelight." + UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: desc.uuid.uuidString,
                                               kAudioSubTapDriftCompensationKey: true]],
        ]
        if let e = check(AudioHardwareCreateAggregateDevice(config as CFDictionary, &device), "create the listener") { return e }

        let rate = Float(format.mSampleRate)
        let analyzer = self.analyzer
        analyzer.singing = Singing(rate: rate)
        if analyzer.singing == nil { NSLog("Wams: no voice isolation on this Mac, turning with the beat") }
        let status = AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { _, input, _, _, _ in
            let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard let b = list.first, let raw = b.mData else { return }
            let ch = max(1, Int(b.mNumberChannels))
            let p = raw.assumingMemoryBound(to: Float.self)
            let frames = Int(b.mDataByteSize) / (4 * ch)
            if ch > 1 {
                analyzer.process(count: frames, rate: rate) { (p[$0 * ch] + p[$0 * ch + 1]) * 0.5 }
            } else if list.count > 1, let raw2 = list[1].mData, list[1].mDataByteSize == b.mDataByteSize {
                let q = raw2.assumingMemoryBound(to: Float.self)
                analyzer.process(count: frames, rate: rate) { (p[$0] + q[$0]) * 0.5 }
            } else {
                analyzer.process(count: frames, rate: rate) { p[$0] }
            }
        }
        if let e = check(status, "connect the listener") { return e }
        return check(AudioDeviceStart(device, proc), "start listening")
    }

    private func close() {
        if let proc { AudioDeviceStop(device, proc); AudioDeviceDestroyIOProcID(device, proc) }
        proc = nil
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
        analyzer.reset()
    }

    func clearError() { error = nil }

    // MARK: Only music

    /// The apps whose sound counts. Videos, calls, games and everything else are never listened to.
    static func isMusic(_ bundle: String) -> Bool {
        var apps = ["com.spotify.client", "com.apple.music"]
        #if CHECKS
        if let more = ProcessInfo.processInfo.environment["WAMS_MUSIC"] { apps = [more] }
        #endif
        let b = bundle.lowercased(); return apps.contains { b == $0 || b.hasPrefix($0 + ".") }          // Spotify may play through a helper of its own
    }
    private static let list = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    /// The music apps that are open, as macOS's sound system knows them.
    private static func music() -> [AudioObjectID] {
        var a = list, n: UInt32 = 0
        let all = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(all, &a, 0, nil, &n) == noErr, n > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(n) / 4)
        guard AudioObjectGetPropertyData(all, &a, 0, nil, &n, &ids) == noErr else { return [] }
        a.mSelector = kAudioProcessPropertyBundleID
        return ids.prefix(Int(n) / 4).filter { id in
            var name: Unmanaged<CFString>?, z = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard withUnsafeMutablePointer(to: &name, { AudioObjectGetPropertyData(id, &a, 0, nil, &z, $0) }) == noErr, let s = name?.takeRetainedValue() else { return false }
            return isMusic(s as String)
        }.sorted()
    }
    /// Whether a music app is playing sound on this Mac right now.
    static var sounding: Bool {
        var a = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningOutput, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        return music().contains { var on: UInt32 = 0, z = UInt32(4); return AudioObjectGetPropertyData($0, &a, 0, nil, &z, &on) == noErr && on != 0 }
    }
    /// Music apps come and go; the listener follows them.
    private func watch() {
        guard !watching else { return }
        watching = true
        var a = Self.list
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, control) { [weak self] _, _ in
            guard let self, self.wanted, Self.music() != self.heard else { return }
            self.close(); let problem = self.open()
            DispatchQueue.main.async {
                guard self.active else { return }
                if let problem { self.error = problem; self.running = false; self.active = false; self.control.async { self.wanted = false } }
                self.onChange()
            }
        }
    }

    /// How long the current speakers or headphones take to play what the Mac sends them, as macOS reports it.
    static func outputDelay() -> Double {
        func read<T>(_ id: AudioObjectID, _ what: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ start: T) -> T {
            var a = AudioObjectPropertyAddress(mSelector: what, mScope: scope, mElement: kAudioObjectPropertyElementMain)
            var value = start, size = UInt32(MemoryLayout<T>.size)
            return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == noErr ? value : start
        }
        let all = kAudioObjectPropertyScopeGlobal, out = kAudioObjectPropertyScopeOutput
        let id = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, all, AudioObjectID(0))
        let rate = read(id, kAudioDevicePropertyNominalSampleRate, all, Float64(48_000))
        var frames = Double(read(id, kAudioDevicePropertyLatency, out, UInt32(0)))
                   + Double(read(id, kAudioDevicePropertySafetyOffset, out, UInt32(0)))
                   + Double(read(id, kAudioDevicePropertyBufferFrameSize, all, UInt32(0)))
        var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: out, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        if AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr, size >= 4 {
            var streams = [AudioObjectID](repeating: 0, count: Int(size) / 4)
            if AudioObjectGetPropertyData(id, &a, 0, nil, &size, &streams) == noErr {
                frames += Double(read(streams[0], kAudioStreamPropertyLatency, all, UInt32(0)))
            }
        }
        return min(max(frames / max(rate, 8000), 0), 4)
    }

    private func check(_ status: OSStatus, _ what: String) -> String? {
        if status == noErr { return nil }
        close()
        return "Couldn't \(what) (error \(status))."
    }
}
