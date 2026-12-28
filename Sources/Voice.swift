import AudioToolbox
import Foundation

/// A sung or spoken syllable. `strength` is about 1 for this singer's usual one.
struct Syllable { var time = 0.0, strength = 1.0 }

/// The singing so far: how many syllables have reached the ear, and how strong the latest was.
/// `voiced` stays true through a held note.
struct Sung { var count = 0, strength = 1.0, voiced = false
    var song = 0                                 // above 0 when these are a song's own words, not syllables picked out by ear
}

/// Lifts the voice out of a song with the voice isolation built into macOS. Runs on this Mac and stores nothing.
final class VoiceIsolator {
    private var unit: AudioUnit?
    private var input: UnsafePointer<Float>?, played = 0.0
    private static let most = 4096
    private(set) var delay = 0.0                 // the voice comes out this much later than the song went in

    init?(rate: Float) {
        var what = AudioComponentDescription(componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_AUSoundIsolation,
                                             componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard let found = AudioComponentFindNext(nil, &what), AudioComponentInstanceNew(found, &unit) == noErr, let unit else { return nil }
        func set<T>(_ what: AudioUnitPropertyID, _ scope: AudioUnitScope, _ value: T) -> Bool {
            var v = value
            return AudioUnitSetProperty(unit, what, scope, 0, &v, UInt32(MemoryLayout<T>.size)) == noErr
        }
        let format = AudioStreamBasicDescription(mSampleRate: Double(rate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        let feed = AURenderCallbackStruct(inputProc: { me, _, _, _, count, list in
            guard let from = Unmanaged<VoiceIsolator>.fromOpaque(me).takeUnretainedValue().input,
                  let to = UnsafeMutableAudioBufferListPointer(list)?.first?.mData else { return kAudioUnitErr_NoConnection }
            memcpy(to, from, Int(count) * 4)
            return noErr
        }, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
        guard set(kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, format),
              set(kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, format),
              set(kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, UInt32(Self.most)),
              set(kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, feed) else { return nil }
        if #available(macOS 15, *) {             // the better model leaves far fewer drums behind
            AudioUnitSetParameter(unit, AudioUnitParameterID(kAUSoundIsolationParam_SoundToIsolate), kAudioUnitScope_Global, 0,
                                  Float(kAUSoundIsolationSoundType_HighQualityVoice), 0)
        }
        guard AudioUnitInitialize(unit) == noErr else { return nil }
        var size = UInt32(8)
        AudioUnitGetProperty(unit, kAudioUnitProperty_Latency, kAudioUnitScope_Global, 0, &delay, &size)
    }

    deinit { if let unit { AudioUnitUninitialize(unit); AudioComponentInstanceDispose(unit) } }

    /// Swaps the song in `sound` for its voice. False if macOS couldn't.
    func isolate(_ sound: inout [Float]) -> Bool {
        guard let unit else { return false }
        var out = [Float](repeating: 0, count: sound.count), fine = true
        sound.withUnsafeBufferPointer { from in out.withUnsafeMutableBufferPointer { to in
            var at = 0
            while at < from.count, fine {
                let n = min(Self.most, from.count - at)
                input = from.baseAddress! + at
                var when = AudioTimeStamp(); when.mSampleTime = played; when.mFlags = .sampleTimeValid
                var flags = AudioUnitRenderActionFlags()
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(n * 4), mData: to.baseAddress! + at))
                fine = AudioUnitRender(unit, &flags, &when, 0, UInt32(n), &list) == noErr
                at += n; played += Double(n)
            }
            input = nil
        } }
        sound = out
        return fine
    }
}

/// Finds where each syllable's vowel opens in a voice.
final class Syllables {
    private let ear = Onsets()
    private static let vowels = 8..<20            // roughly 250 to 4000 Hz: skips breath, "s" and leftover bass
    // Tuned on spoken words laid over drums and chords at known times.
    private static let faint: Float = 0.12, least: Float = 1.0, part: Float = 0.25, quiet: Float = 0.1, gap = 9
    private var old = [[Float]](repeating: [Float](repeating: 0, count: 24), count: 4)
    private var rises: [Float] = [], louds: [Float] = []   // the last few readings
    private var steady: Float = 0                // share of the last half second or so with a voice in it
    var voiced: Bool { steady > 0.6 }            // leftover drums are too short to get this far
    private var peak: Float = 0.003, usual: Float = 0, usualLoud: Float = 0, since = 100

    func reset() {
        steady = 0; ear.reset(); old = old.map { $0.map { _ in 0 } }; rises.removeAll(); louds.removeAll()
        peak = 0.003; usual = 0; usualLoud = 0; since = 100
    }

    /// `song` is how loud the whole song has been lately; whispers of leftover music far below it are ignored.
    func push(_ x: Float, rate: Float, at time: Double, song: Float) -> Syllable? {
        guard let bands = ear.slices(x, rate: rate) else { return nil }
        let loud = Self.vowels.reduce(Float(0)) { $0 + bands[$1] * bands[$1] }.squareRoot()
        steady += ((loud > song * 0.035 ? 1 : 0) - steady) * 0.025
        peak = max(peak * 0.9985, loud, song * Self.faint, 0.0003)
        let now = bands.map { log(1 + 60 * $0 / peak) / log(61) }
        var rise: Float = 0
        for i in Self.vowels {                    // a sliding or wavering note is not a new syllable
            let b = old[3]
            rise += max(0, now[i] - max(b[i], b[i - 1], b[i + 1]))
        }
        old = [now, old[0], old[1], old[2]]
        rises.append(rise); louds.append(loud); since += 1
        if rises.count > 9 { rises.removeFirst(); louds.removeFirst() }
        usual *= 0.9985
        guard rises.count == 9 else { return nil }
        // The middle reading must be the steepest nearby, and the vowel must hold after it: a click dies away at once.
        let r = rises[4], held = min(louds[6], louds[7])
        guard r > Self.least, r > usual * Self.part, r >= rises.max()!, since > Self.gap, held > peak * Self.quiet else { return nil }
        since = 0
        usual = usual > 0 ? usual + (min(r, usual * 2) - usual) * 0.2 : r * 0.5
        let top = louds[4...].max()!
        usualLoud = usualLoud > 0 ? usualLoud + (top - usualLoud) * 0.15 : top
        return Syllable(time: time - 0.072, strength: Double(min(max(top / usualLoud, 0.5), 1.5)))
    }
}

/// Follows the singing in a song: the voice is lifted out, then listened to for syllables.
final class Singing {
    private let rate: Float
    private let isolator: VoiceIsolator, syllables = Syllables()
    private var song: Float = 0

    init?(rate: Float) {
        guard let i = VoiceIsolator(rate: rate) else { return nil }
        isolator = i; self.rate = rate
    }

    var voiced: Bool { syllables.voiced }

    func reset() { syllables.reset(); song = 0 }

    /// Takes a stretch of the song that ends at `now`. Syllable times are when they were in the song. Nil if macOS stopped isolating.
    func listen(_ sound: [Float], now: TimeInterval) -> [Syllable]? {
        guard !sound.isEmpty else { return [] }
        let loud = (sound.reduce(0) { $0 + $1 * $1 } / Float(sound.count)).squareRoot()
        song = max(song * exp(-Float(sound.count) / rate / 6), loud)
        var voice = sound
        guard isolator.isolate(&voice) else { return nil }
        var found: [Syllable] = []
        for (i, x) in voice.enumerated() where x.isFinite {
            let at = now - Double(voice.count - 1 - i) / Double(rate) - isolator.delay
            if let s = syllables.push(x, rate: rate, at: at, song: song) { found.append(s) }
        }
        return found
    }
}
