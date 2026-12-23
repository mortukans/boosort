import AVFoundation
import Foundation

/// The sound names shared by all games. A game adds its own in an extension:
///     extension SoundName { static let slurpShort = SoundName("slurp_short") }
struct SoundName: Hashable {
    let file: String

    init(_ file: String) {
        self.file = file
    }

    static let button = SoundName("button")
    static let coin = SoundName("coin")
    static let win = SoundName("win")
    static let fail = SoundName("fail")
    static let star1 = SoundName("star1")
    static let star2 = SoundName("star2")
    static let star3 = SoundName("star3")
    static let unlock = SoundName("unlock")
    static let hint = SoundName("hint")
    static let popup = SoundName("popup")

    /// combo1 to combo5; higher combos keep the fifth sound.
    static func combo(_ step: Int) -> SoundName {
        return SoundName("combo\(min(5, max(1, step)))")
    }

    static let common: [SoundName] = [
        .button, .coin, .win, .fail, .star1, .star2, .star3, .unlock, .hint, .popup,
        .combo(1), .combo(2), .combo(3), .combo(4), .combo(5)
    ]

    /// star1 to star3.
    static func star(_ index: Int) -> SoundName {
        return SoundName("star\(min(3, max(1, index)))")
    }
}

/// Sounds and music.
///
/// - The "ambient" session respects the silent switch and lets the player's own music go on.
/// - Effects run through one AVAudioEngine on its own queue (EffectPlayer below). A sound that is played faster or
///   slower is worked out once in memory, like the prototype's playbackRate. No live speed unit (R01 B-008).
/// - Sounds with variants (sounds.json "pick": "random, no repeat") pick one at random, never the same twice in a row.
/// - Volume: by default each sound uses its sounds.json mix level. `play(_:volume:)` with a volume uses that volume
///   as given (the board passes the sounds.json values already).
/// - Music: music_loop at 0.40, fades in over 600 ms, ducks to 40% while win/fail play.
@MainActor
final class AudioManager {
    /// All effects. Its work runs on its own queue, never on the main thread (R01 B-022).
    private let effects = EffectPlayer()
    private var lastVariant: [String: String] = [:]
    private var lastStart: [String: Date] = [:]

    private var isMusicOn = true
    private var isSoundOn = true
    private var isSuspended = false
    private var isDucked = false
    private var duckToken = 0
    private var interruptionObserver: NSObjectProtocol?
    private var hintObserver: NSObjectProtocol?

    var musicVolume: Float = BooSoundCatalog.musicVolume {
        didSet { effects.setMusicVolume(currentMusicTarget, fade: 0) }
    }

    /// Read-only state for the settings screen and tests.
    var soundEnabled: Bool { return isSoundOn }
    var musicEnabled: Bool { return isMusicOn }

    init() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let isOver = raw == AVAudioSession.InterruptionType.ended.rawValue
            Task { @MainActor [weak self] in
                if isOver, self?.isSuspended == false {
                    self?.effects.resume { [weak self] in self?.updateMusic() }
                }
            }
        }
        // The player started or stopped their own music: ours steps back or returns (R01 B-071).
        hintObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.silenceSecondaryAudioHintNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateMusic()
            }
        }
    }

    /// Call once at launch with the game's own sounds added to the common ones.
    /// Every sound in sounds.json is loaded as well, whatever the list says.
    func prepare(sounds: [SoundName], musicFile: String? = "music_loop") {
        var names: [String] = []
        for item in BooSoundCatalog.all {
            names.append(item.name)
        }
        for sound in SoundName.common + sounds where !names.contains(sound.file) {
            names.append(sound.file)
        }
        // Reading 45 files takes a while: not on the main thread, so the first screen is there sooner.
        effects.prepare(files: names.map { filesToLoad($0) }, musicFile: musicFile) { [weak self] in self?.updateMusic() }
    }

    func apply(musicOn: Bool, soundOn: Bool) {
        isMusicOn = musicOn
        isSoundOn = soundOn
        if !soundOn {
            effects.stopAll()
        }
        updateMusic()
    }

    /// Plays a sound. `volume` nil = the sounds.json mix level; a number = exactly that volume (0...1).
    func play(_ sound: SoundName, volume: Float? = nil) {
        play(sound, volume: volume, rate: 1)
    }

    /// Plays a sound faster or slower. `rate` 1.5 = 1.5 times as fast and higher, 0.62 = slower and lower.
    /// `gain` multiplies the volume (the prototype plays "land" with button at 0.4).
    func play(_ sound: SoundName, volume: Float? = nil, rate: Float, gain: Float = 1) {
        guard isSoundOn, !isSuspended else { return }
        let name = sound.file
        let spec = BooSoundCatalog.spec(named: name)
        let now = Date()
        if let spec = spec, spec.minGap > 0, let last = lastStart[name], now.timeIntervalSince(last) < spec.minGap {
            return
        }
        let file = pickFile(name)
        lastStart[name] = now
        let level = (volume ?? BooSoundCatalog.volume(for: name)) * gain
        effects.play(file: file, orElse: name, volume: min(1, max(0, level)), rate: rate)
        if let spec = spec, spec.ducksMusic {
            duckMusic(seconds: spec.seconds * 0.8)
        }
    }

    /// Plays a sound `semitones` higher (negative = lower).
    func play(_ sound: SoundName, semitones: Float, volume: Float? = nil) {
        play(sound, volume: volume, rate: AudioManager.rate(semitones: semitones))
    }

    /// The pour: ghost_swirl climbs with every joining move in a row (`step` 0 = first pour, capped at 6).
    /// Same scale as the prototype: 0, 2, 4, 7, 9, 12, 14 half-steps, played at half that.
    func playPour(step: Int, volume: Float? = nil) {
        let scale: [Float] = [0, 2, 4, 7, 9, 12, 14]
        let index = min(6, max(0, step))
        play(SoundName("ghost_swirl"), semitones: scale[index] * 0.5, volume: volume)
    }

    /// Pushes the music down to 40% for `seconds`, then lets it come back. Win and fail do this by themselves.
    func duckMusic(seconds: Double) {
        duckToken += 1
        let token = duckToken
        isDucked = true
        effects.setMusicVolume(currentMusicTarget, fade: 0.08)
        let wait = UInt64(max(0.1, seconds) * 1_000_000_000)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: wait)
            guard let self = self, self.duckToken == token else { return }
            self.isDucked = false
            self.effects.setMusicVolume(self.currentMusicTarget, fade: 1.0)
        }
    }

    /// Stops every effect that is still sounding (for example when a panel closes the level).
    func stopEffects() {
        effects.stopAll()
    }

    /// While an ad is on screen or the app is in the background.
    func suspend() {
        isSuspended = true
        effects.suspend()
    }

    func resume() {
        isSuspended = false
        effects.resume { [weak self] in self?.updateMusic() }
    }

    /// 2^(semitones/12).
    static func rate(semitones: Float) -> Float {
        return Float(pow(2.0, Double(semitones) / 12.0))
    }

    // MARK: Private

    private var currentMusicTarget: Float {
        return isDucked ? musicVolume * BooSoundCatalog.duckFactor : musicVolume
    }

    private func updateMusic() {
        effects.setMusic(isOn: isMusicOn && !isSuspended, volume: currentMusicTarget, fade: BooSoundCatalog.musicFadeIn)
    }

    /// Random variant, never the one that played last time.
    private func pickFile(_ name: String) -> String {
        let files: [String] = filesToLoad(name)
        guard files.count > 1 else { return files.first ?? name }
        var index = Int.random(in: 0..<files.count)
        if files[index] == lastVariant[name] {
            index = (index + 1) % files.count
        }
        let chosen = files[index]
        lastVariant[name] = chosen
        return chosen
    }

    /// All variants of a sound. A name that is not in the catalog has one file of the same name.
    private func filesToLoad(_ name: String) -> [String] {
        return BooSoundCatalog.spec(named: name)?.files ?? [name]
    }
}

/// R01 B-008, B-022: the effects, rebuilt.
///
/// - One serial queue owns the engine. `AVAudioPlayerNode.play()` waits for the sound hardware; that wait is no longer
///   on the main thread.
/// - The players start once and keep running. A new sound only hands over its buffer (`.interrupts`), so nothing is
///   stopped, changed and started again for every sound.
/// - The music player is here too. Two threads that start sound at the same moment can wait for each other for a whole
///   minute (seen twice in the R02 tests: music on the main thread, effects here, the app stood still on its logo).
/// - Faster and slower sounds are resampled once and kept. The crash of the review build was inside Apple's live speed
///   unit (AUVarispeed); that unit is not used any more.
///
/// `@unchecked Sendable`: every stored value is touched on `queue` only.
private final class EffectPlayer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "boosort.effects", qos: .userInitiated)
    private let voicesPerFormat = 12
    private let engine = AVAudioEngine()
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    /// "ghost_swirl_2|1.122": the same sound at another speed.
    private var resampled: [String: AVAudioPCMBuffer] = [:]
    private var voices: [String: [AVAudioPlayerNode]] = [:]
    private var nextVoice: [String: Int] = [:]
    private var isSuspended = false
    private var music: AVAudioPlayer?
    private var engineObserver: NSObjectProtocol?

    init() {
        // Headphones in or out, route changes: the engine stops itself and must be started again.
        engineObserver = NotificationCenter.default.addObserver(
            forName: NSNotification.Name.AVAudioEngineConfigurationChange,
            object: engine,
            queue: nil
        ) { [weak self] _ in
            guard let self = self else { return }
            self.queue.async { self.startIfNeeded() }
        }
    }

    /// Starts the audio session, reads all files, starts the engine. `ready` runs on the main thread once the session
    /// is active, before the files are read.
    func prepare(files groups: [[String]], musicFile: String?, ready: @escaping @MainActor () -> Void) {
        queue.async {
            self.activateSession()
            if self.music == nil, let musicFile = musicFile, let url = EffectPlayer.fileURL(musicFile) {
                self.music = try? AVAudioPlayer(contentsOf: url)
                self.music?.numberOfLoops = -1
                self.music?.volume = 0
            }
            Task { @MainActor in ready() }
            for files in groups {
                for file in files { self.load(file) }
            }
            self.startIfNeeded()
        }
    }

    func play(file: String, orElse fallback: String, volume: Float, rate: Float) {
        let askedAt = DispatchTime.now().uptimeNanoseconds
        queue.async {
            // Asked while the files were still being read or the phone was busy: too late is worse than silent.
            guard DispatchTime.now().uptimeNanoseconds - askedAt < 250_000_000, !self.isSuspended else { return }
            // A missing variant falls back to the plain file.
            if self.buffers[file] == nil { self.load(fallback) }
            let name = self.buffers[file] != nil ? file : fallback
            guard let buffer = self.buffer(name, rate: rate) else { return }
            self.startIfNeeded()
            guard self.engine.isRunning else { return }
            let key = EffectPlayer.formatKey(buffer.format)
            guard let pool = self.voices[key], !pool.isEmpty else { return }
            let index = (self.nextVoice[key] ?? 0) % pool.count
            self.nextVoice[key] = index + 1
            let player = pool[index]
            player.volume = volume
            player.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
            if !player.isPlaying { player.play() }
        }
    }

    /// Starts or pauses the music. Never over the player's own music.
    func setMusic(isOn: Bool, volume: Float, fade: Double) {
        queue.async {
            guard let music = self.music else { return }
            if isOn, !self.isSuspended, !AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint {
                if !music.isPlaying {
                    music.volume = 0
                    music.play()
                }
                music.setVolume(volume, fadeDuration: fade)
            } else {
                music.pause()
            }
        }
    }

    func setMusicVolume(_ volume: Float, fade: Double) {
        queue.async {
            guard let music = self.music, music.isPlaying else { return }
            music.setVolume(volume, fadeDuration: fade)
        }
    }

    /// Silence now. The players start again with the next sound.
    func stopAll() {
        queue.async { self.stopPlayers() }
    }

    func suspend() {
        queue.async {
            self.isSuspended = true
            self.music?.pause()
            self.stopPlayers()
            self.engine.pause()
        }
    }

    /// `ready` runs on the main thread once the audio session is active again.
    func resume(ready: @escaping @MainActor () -> Void) {
        queue.async {
            self.isSuspended = false
            self.activateSession()
            self.startIfNeeded()
            Task { @MainActor in ready() }
        }
    }

    // MARK: On the queue

    private func activateSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [])
        try? session.setActive(true, options: [])
    }

    private func startIfNeeded() {
        guard !isSuspended, !engine.isRunning, !voices.isEmpty else { return }
        // After a stop the players may still say "playing". Stopped ones start again with their next sound.
        stopPlayers()
        engine.prepare()
        try? engine.start()
    }

    private func stopPlayers() {
        for pool in voices.values {
            for player in pool { player.stop() }
        }
    }

    private func load(_ file: String) {
        guard buffers[file] == nil, let url = EffectPlayer.fileURL(file) else { return }
        do {
            let audioFile = try AVAudioFile(forReading: url)
            let format = audioFile.processingFormat
            let frames = AVAudioFrameCount(audioFile.length)
            guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
            try audioFile.read(into: buffer)
            buffers[file] = buffer
            makeVoicesIfNeeded(for: format)
        } catch {
            return
        }
    }

    private func makeVoicesIfNeeded(for format: AVAudioFormat) {
        let key = EffectPlayer.formatKey(format)
        guard voices[key] == nil else { return }
        var pool: [AVAudioPlayerNode] = []
        for _ in 0..<voicesPerFormat {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            pool.append(player)
        }
        voices[key] = pool
    }

    private func buffer(_ name: String, rate: Float) -> AVAudioPCMBuffer? {
        guard let source = buffers[name] else { return nil }
        let speed = Double(min(4, max(0.25, rate)))
        if abs(speed - 1) < 0.001 { return source }
        let key = "\(name)|\(Int((speed * 1000).rounded()))"
        if let found = resampled[key] { return found }
        guard let made = EffectPlayer.resample(source, speed: speed) else { return source }
        resampled[key] = made
        return made
    }

    /// Reads the samples `speed` times as fast, with a smooth curve through four neighbors (Catmull-Rom).
    private static func resample(_ source: AVAudioPCMBuffer, speed: Double) -> AVAudioPCMBuffer? {
        let count = Int(source.frameLength)
        let length = Int(Double(count) / speed)
        guard count > 4, length > 0, let input = source.floatChannelData,
              let result = AVAudioPCMBuffer(pcmFormat: source.format, frameCapacity: AVAudioFrameCount(length)),
              let output = result.floatChannelData, !source.format.isInterleaved else { return nil }
        result.frameLength = AVAudioFrameCount(length)
        let last = count - 1
        for channel in 0..<Int(source.format.channelCount) {
            let from: UnsafeMutablePointer<Float> = input[channel]
            let to: UnsafeMutablePointer<Float> = output[channel]
            for i in 0..<length {
                let position = Double(i) * speed
                let k = min(last, Int(position))
                let t = Float(position - Double(k))
                let a = from[max(0, k - 1)]
                let b = from[k]
                let c = from[min(last, k + 1)]
                let d = from[min(last, k + 2)]
                let c1: Float = 0.5 * (c - a)
                let c2: Float = a - 2.5 * b + 2 * c - 0.5 * d
                let c3: Float = 0.5 * (d - a) + 1.5 * (b - c)
                to[i] = ((c3 * t + c2) * t + c1) * t + b
            }
        }
        return result
    }

    private static func formatKey(_ format: AVAudioFormat) -> String {
        return "\(format.channelCount)-\(Int(format.sampleRate))"
    }

    static func fileURL(_ name: String) -> URL? {
        for ext in ["m4a", "caf", "wav", "mp3"] {
            if let url = Bundle.main.url(forResource: name, withExtension: ext) { return url }
            if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "audio") { return url }
        }
        return nil
    }
}
