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
}

/// Sounds and music. The "ambient" session respects the silent switch and lets the player's own music go on.
@MainActor
final class AudioManager {
    private let voicesPerSound = 4
    private let extensions = ["m4a", "caf", "wav", "mp3"]

    private var pools: [SoundName: [AVAudioPlayer]] = [:]
    private var nextVoice: [SoundName: Int] = [:]
    private var music: AVAudioPlayer?
    private var isMusicOn = true
    private var isSoundOn = true
    private var isSuspended = false
    private var interruptionObserver: NSObjectProtocol?

    var musicVolume: Float = 0.45 {
        didSet { music?.volume = musicVolume }
    }

    init() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let isOver = raw == AVAudioSession.InterruptionType.ended.rawValue
            Task { @MainActor [weak self] in
                if isOver { self?.updateMusic() }
            }
        }
    }

    /// Call once at launch with the game's own sounds added to the common ones.
    func prepare(sounds: [SoundName], musicFile: String? = "music_loop") {
        activateSession()
        for sound in SoundName.common + sounds {
            loadPool(sound)
        }
        if let musicFile = musicFile, let url = fileURL(musicFile) {
            music = try? AVAudioPlayer(contentsOf: url)
            music?.numberOfLoops = -1
            music?.volume = musicVolume
            music?.prepareToPlay()
        }
        updateMusic()
    }

    func apply(musicOn: Bool, soundOn: Bool) {
        isMusicOn = musicOn
        isSoundOn = soundOn
        if !soundOn {
            pools.values.forEach { pool in pool.forEach { $0.stop() } }
        }
        updateMusic()
    }

    func play(_ sound: SoundName, volume: Float = 1) {
        guard isSoundOn, !isSuspended else { return }
        guard let pool = pools[sound], !pool.isEmpty else { return }
        let index = (nextVoice[sound] ?? 0) % pool.count
        nextVoice[sound] = index + 1
        let player = pool[index]
        player.volume = volume
        player.currentTime = 0
        player.play()
    }

    /// While an ad is on screen or the app is in the background.
    func suspend() {
        isSuspended = true
        music?.pause()
        pools.values.forEach { pool in pool.forEach { $0.stop() } }
    }

    func resume() {
        isSuspended = false
        activateSession()
        updateMusic()
    }

    // MARK: Private

    private func activateSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [])
        try? session.setActive(true, options: [])
    }

    private func updateMusic() {
        guard let music = music else { return }
        let playerHasOwnMusic = AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint
        if isMusicOn, !isSuspended, !playerHasOwnMusic {
            if !music.isPlaying { music.play() }
        } else {
            music.pause()
        }
    }

    private func loadPool(_ sound: SoundName) {
        guard pools[sound] == nil, let url = fileURL(sound.file) else { return }
        var pool: [AVAudioPlayer] = []
        for _ in 0..<voicesPerSound {
            if let player = try? AVAudioPlayer(contentsOf: url) {
                player.prepareToPlay()
                pool.append(player)
            }
        }
        pools[sound] = pool
    }

    private func fileURL(_ name: String) -> URL? {
        for ext in extensions {
            if let url = Bundle.main.url(forResource: name, withExtension: ext) { return url }
            if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "audio") { return url }
        }
        return nil
    }
}
