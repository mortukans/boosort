import Foundation

/// One sound from package/09_AUDIO/sounds.json, copied into code so the app needs no extra resource file.
/// If sounds.json changes, update the table below (it is a plain transcription, same order).
struct BooSoundSpec {
    /// The event name, also the base file name ("ghost_swirl").
    let name: String
    /// Mix level on top of the already balanced file (sounds.json "volume").
    let volume: Float
    /// Variant file names without extension. Empty: the sound has one file, `name`.m4a.
    let variants: [String]
    /// The vibration sounds.json gives this sound.
    let haptic: HapticKind
    /// tick, sfx, sting, reward, voice, music.
    let group: String
    /// Length of the main file in seconds (used to duck the music under stings).
    let seconds: Double
    /// The same sound never starts again sooner than this (coins 60 ms apart, snore at most every 10 s).
    let minGap: Double

    /// Files to load, in order. Variant 1 has the same content as the plain file, so the plain file is skipped when variants exist.
    var files: [String] {
        return variants.isEmpty ? [name] : variants
    }

    /// Win and fail push the music down for their length.
    var ducksMusic: Bool {
        return group == "sting"
    }
}

enum BooSoundCatalog {
    /// Music file name without extension.
    static let musicFile = "music_loop"
    /// sounds.json: music_loop volume 0.40.
    static let musicVolume: Float = 0.40
    /// "Duck by 8 dB" = about 40% of the music volume (the prototype uses 0.4 too).
    static let duckFactor: Float = 0.4
    /// "Fade in over 600 ms".
    static let musicFadeIn: Double = 0.6

    static let all: [BooSoundSpec] = [
        spec("button", 0.55, ["button_1", "button_2", "button_3"], .light, "tick", 0.194),
        spec("coin", 0.7, ["coin_1", "coin_2", "coin_3"], .light, "sfx", 0.469, minGap: 0.06),
        spec("win", 0.85, [], .success, "sting", 2.578),
        spec("fail", 0.85, [], .error, "sting", 2.456),
        spec("star1", 0.75, [], .light, "reward", 1.832),
        spec("star2", 0.75, [], .medium, "reward", 1.832),
        spec("star3", 0.75, [], .heavy, "reward", 2.116),
        spec("unlock", 0.75, [], .success, "reward", 2.307),
        spec("combo1", 0.7, [], .light, "sfx", 1.53),
        spec("combo2", 0.7, [], .light, "sfx", 1.465),
        spec("combo3", 0.7, [], .medium, "sfx", 1.474),
        spec("combo4", 0.7, [], .medium, "sfx", 1.37),
        spec("combo5", 0.7, [], .rigid, "sfx", 1.327),
        spec("hint", 0.7, [], .soft, "sfx", 1.564),
        spec("popup", 0.55, [], .soft, "tick", 0.6),
        spec("ghost_swirl", 0.7, ["ghost_swirl_1", "ghost_swirl_2", "ghost_swirl_3", "ghost_swirl_4"], .soft, "sfx", 0.609),
        spec("giggle", 0.65, ["giggle_1", "giggle_2", "giggle_3", "giggle_4"], .none, "voice", 0.673),
        spec("cork_pop", 0.7, ["cork_pop_1", "cork_pop_2"], .rigid, "sfx", 0.328),
        spec("whoosh_free", 0.75, [], .medium, "reward", 2.114),
        spec("candle_light", 0.7, ["candle_light_1", "candle_light_2"], .soft, "sfx", 1.746),
        spec("snore", 0.65, ["snore_1", "snore_2"], .none, "voice", 1.507, minGap: 10),
        spec("boo_soft", 0.65, ["boo_soft_1", "boo_soft_2", "boo_soft_3"], .light, "voice", 0.837)
    ]

    private static let byName: [String: BooSoundSpec] = {
        var result: [String: BooSoundSpec] = [:]
        for item in all {
            result[item.name] = item
        }
        return result
    }()

    static func spec(named name: String) -> BooSoundSpec? {
        return byName[name]
    }

    static func haptic(for name: String) -> HapticKind {
        return byName[name]?.haptic ?? .none
    }

    /// Mix volume from sounds.json, 1 for sounds that are not in the list.
    static func volume(for name: String) -> Float {
        return byName[name]?.volume ?? 1
    }

    private static func spec(
        _ name: String, _ volume: Float, _ variants: [String], _ haptic: HapticKind, _ group: String, _ seconds: Double,
        minGap: Double = 0
    ) -> BooSoundSpec {
        return BooSoundSpec(
            name: name, volume: volume, variants: variants, haptic: haptic, group: group, seconds: seconds, minGap: minGap
        )
    }
}
