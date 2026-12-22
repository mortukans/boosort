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
/// - Effects run through one AVAudioEngine: a small pool of voices, each a player node plus a varispeed unit,
///   so a sound can be played faster/slower and higher/lower (real pitch, like the prototype's playbackRate).
/// - Sounds with variants (sounds.json "pick": "random, no repeat") pick one at random, never the same twice in a row.
/// - Volume: by default each sound uses its sounds.json mix level. `play(_:volume:)` with a volume uses that volume
///   as given (the board passes the sounds.json values already).
/// - Music: music_loop at 0.40, fades in over 600 ms, ducks to 40% while win/fail play.
@MainActor
final class AudioManager {
    private let voicesPerFormat = 12
    private let extensions = ["m4a", "caf", "wav", "mp3"]

    private final class Voice {
        let player = AVAudioPlayerNode()
        let speed = AVAudioUnitVarispeed()
    }

    private let engine = AVAudioEngine()
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    private var voices: [String: [Voice]] = [:]
    private var nextVoice: [String: Int] = [:]
    private var lastVariant: [String: String] = [:]
    private var lastStart: [String: Date] = [:]

    private var music: AVAudioPlayer?
    private var isMusicOn = true
    private var isSoundOn = true
    private var isSuspended = false
    private var isDucked = false
    private var duckToken = 0
    private var interruptionObserver: NSObjectProtocol?
    private var engineObserver: NSObjectProtocol?

    var musicVolume: Float = BooSoundCatalog.musicVolume {
        didSet { music?.volume = currentMusicTarget }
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
                if isOver {
                    self?.startEngineIfNeeded()
                    self?.updateMusic()
                }
            }
        }
        // Headphones in or out, route changes: the engine stops itself and must be started again.
        engineObserver = NotificationCenter.default.addObserver(
            forName: NSNotification.Name.AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.startEngineIfNeeded()
            }
        }
    }

    /// Call once at launch with the game's own sounds added to the common ones.
    /// Every sound in sounds.json is loaded as well, whatever the list says.
    func prepare(sounds: [SoundName], musicFile: String? = "music_loop") {
        activateSession()
        var names: [String] = []
        for item in BooSoundCatalog.all {
            names.append(item.name)
        }
        for sound in SoundName.common + sounds where !names.contains(sound.file) {
            names.append(sound.file)
        }
        for name in names {
            load(name)
        }
        startEngineIfNeeded()
        if let musicFile = musicFile, music == nil, let url = fileURL(musicFile) {
            music = try? AVAudioPlayer(contentsOf: url)
            music?.numberOfLoops = -1
            music?.volume = 0
            music?.prepareToPlay()
        }
        updateMusic()
    }

    func apply(musicOn: Bool, soundOn: Bool) {
        isMusicOn = musicOn
        isSoundOn = soundOn
        if !soundOn {
            stopAllVoices()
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
        guard let file = pickFile(name), let buffer = buffers[file] else { return }
        lastStart[name] = now
        let level = (volume ?? BooSoundCatalog.volume(for: name)) * gain
        start(buffer: buffer, volume: min(1, max(0, level)), rate: rate)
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
        if let music = music, music.isPlaying {
            music.setVolume(currentMusicTarget, fadeDuration: 0.08)
        }
        let wait = UInt64(max(0.1, seconds) * 1_000_000_000)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: wait)
            guard let self = self, self.duckToken == token else { return }
            self.isDucked = false
            if let music = self.music, music.isPlaying {
                music.setVolume(self.currentMusicTarget, fadeDuration: 1.0)
            }
        }
    }

    /// Stops every effect that is still sounding (for example when a panel closes the level).
    func stopEffects() {
        stopAllVoices()
    }

    /// While an ad is on screen or the app is in the background.
    func suspend() {
        isSuspended = true
        music?.pause()
        stopAllVoices()
        engine.pause()
    }

    func resume() {
        isSuspended = false
        activateSession()
        startEngineIfNeeded()
        updateMusic()
    }

    /// 2^(semitones/12).
    static func rate(semitones: Float) -> Float {
        return Float(pow(2.0, Double(semitones) / 12.0))
    }

    // MARK: Private

    private var currentMusicTarget: Float {
        return isDucked ? musicVolume * BooSoundCatalog.duckFactor : musicVolume
    }

    private func activateSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [])
        try? session.setActive(true, options: [])
    }

    private func startEngineIfNeeded() {
        guard !isSuspended, !engine.isRunning, !voices.isEmpty else { return }
        engine.prepare()
        try? engine.start()
    }

    private func updateMusic() {
        guard let music = music else { return }
        let playerHasOwnMusic = AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint
        if isMusicOn, !isSuspended, !playerHasOwnMusic {
            if !music.isPlaying {
                music.volume = 0
                music.play()
            }
            music.setVolume(currentMusicTarget, fadeDuration: BooSoundCatalog.musicFadeIn)
        } else {
            music.pause()
        }
    }

    /// Random variant, never the one that played last time.
    private func pickFile(_ name: String) -> String? {
        var files: [String] = []
        if let spec = BooSoundCatalog.spec(named: name) {
            for file in spec.files where buffers[file] != nil {
                files.append(file)
            }
        }
        if files.isEmpty {
            return buffers[name] != nil ? name : nil
        }
        if files.count == 1 {
            return files[0]
        }
        var index = Int.random(in: 0..<files.count)
        if files[index] == lastVariant[name] {
            index = (index + 1) % files.count
        }
        let chosen = files[index]
        lastVariant[name] = chosen
        return chosen
    }

    private func start(buffer: AVAudioPCMBuffer, volume: Float, rate: Float) {
        startEngineIfNeeded()
        guard engine.isRunning else { return }
        let key = formatKey(buffer.format)
        guard let pool = voices[key], !pool.isEmpty else { return }
        let index = (nextVoice[key] ?? 0) % pool.count
        nextVoice[key] = index + 1
        let voice = pool[index]
        voice.player.stop()
        voice.speed.rate = min(4, max(0.25, rate))
        voice.player.volume = volume
        voice.player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        voice.player.play()
    }

    private func stopAllVoices() {
        for pool in voices.values {
            for voice in pool {
                voice.player.stop()
            }
        }
    }

    /// Loads every file of a sound (all variants) into memory.
    private func load(_ name: String) {
        var files: [String] = []
        if let spec = BooSoundCatalog.spec(named: name) {
            files = spec.files
        } else {
            files = [name]
        }
        // A missing variant falls back to the plain file.
        var loadedAny = false
        for file in files {
            if loadBuffer(file) { loadedAny = true }
        }
        if !loadedAny, files != [name] {
            _ = loadBuffer(name)
        }
    }

    private func loadBuffer(_ file: String) -> Bool {
        if buffers[file] != nil { return true }
        guard let url = fileURL(file) else { return false }
        do {
            let audioFile = try AVAudioFile(forReading: url)
            let format = audioFile.processingFormat
            let frames = AVAudioFrameCount(audioFile.length)
            guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return false }
            try audioFile.read(into: buffer)
            buffers[file] = buffer
            makeVoicesIfNeeded(for: format)
            return true
        } catch {
            return false
        }
    }

    private func makeVoicesIfNeeded(for format: AVAudioFormat) {
        let key = formatKey(format)
        guard voices[key] == nil else { return }
        var pool: [Voice] = []
        for _ in 0..<voicesPerFormat {
            let voice = Voice()
            engine.attach(voice.player)
            engine.attach(voice.speed)
            engine.connect(voice.player, to: voice.speed, format: format)
            engine.connect(voice.speed, to: engine.mainMixerNode, format: format)
            pool.append(voice)
        }
        voices[key] = pool
    }

    private func formatKey(_ format: AVAudioFormat) -> String {
        return "\(format.channelCount)-\(Int(format.sampleRate))"
    }

    private func fileURL(_ name: String) -> URL? {
        for ext in extensions {
            if let url = Bundle.main.url(forResource: name, withExtension: ext) { return url }
            if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "audio") { return url }
        }
        return nil
    }
}
