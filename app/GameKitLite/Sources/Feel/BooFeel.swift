import Foundation

/// Every sound + vibration event of GAME-DESIGN.md section 11, in one place.
/// Use: `services.feel(.pour(step: 2))`, `services.feel(.refused)`, `services.feel(.star(3))`.
///
/// Sound volumes come from sounds.json; the speed/gain tweaks (select, land, refused) are the prototype's audio.js MAP.
/// Vibrations follow the GAME-DESIGN table where it names the event; stars and `.sound(_)` use sounds.json's "haptic".
enum BooFeel {
    /// Any button (touch-down). button, light.
    case button
    /// A ghost is picked up. boo_soft at 38%, 1.5x speed. selection.
    case select
    /// Ghosts swirl into another jar; `step` = joining moves in a row (0 = first), pitch climbs up to 6. light.
    case pour(step: Int)
    /// Ghosts land. button at 40%, 0.8x speed. No vibration.
    case land
    /// A move is not allowed. popup 0.62x speed. warning.
    case refused
    /// Shy swap or a family melts. giggle, light.
    case giggle
    /// A jar is complete. cork_pop, medium.
    case cork
    /// The big ghost floats away (80 ms after cork). whoosh_free, soft.
    case bigGhostFlies
    /// Family word 1 to 5 (x2, x3 ...). combo1...combo5, no vibration.
    case familyWord(step: Int)
    /// A ghost or coin reaches the counter. coin, no vibration.
    case coin
    /// A sleeping ghost wakes up. boo_soft, light.
    case sleeperWakes
    /// A sleeping ghost on the board (at most every 10 s, enforced by AudioManager). snore, quiet, no vibration.
    case snore
    /// Lock opens, level starts, room lights up. candle_light, light.
    case candle
    /// Level complete. win (ducks music), success.
    case win
    /// Star 1...3 lands on the win panel. star1...3, light/medium/heavy (sounds.json).
    case star(Int)
    /// Stuck, candle out. fail (ducks music), error.
    case fail
    /// Hint appears. hint, light.
    case hint
    /// A panel or sheet springs in. popup, no vibration.
    case panel
    /// Item bought, extra jar. unlock, medium.
    case unlock
    /// Any other sound by name, with its sounds.json vibration.
    case sound(SoundName)
}

@MainActor
extension GameServices {
    /// Plays the sound and the vibration of an event. Both respect the player's switches in Settings.
    func feel(_ event: BooFeel) {
        switch event {
        case .button:
            audio.play(.button)
            haptics.tap()
        case .select:
            audio.play(SoundName("boo_soft"), rate: 1.5, gain: 0.38)
            haptics.tick()
        case .pour(let step):
            audio.playPour(step: step)
            haptics.tap()
        case .land:
            audio.play(.button, rate: 0.8, gain: 0.4)
        case .refused:
            audio.play(.popup, rate: 0.62, gain: 0.9)
            haptics.warning()
        case .giggle:
            audio.play(SoundName("giggle"))
            haptics.tap()
        case .cork:
            audio.play(SoundName("cork_pop"))
            haptics.thump()
        case .bigGhostFlies:
            audio.play(SoundName("whoosh_free"))
            haptics.puff()
        case .familyWord(let step):
            audio.play(.combo(step))
        case .coin:
            audio.play(.coin)
        case .sleeperWakes:
            audio.play(SoundName("boo_soft"))
            haptics.tap()
        case .snore:
            audio.play(SoundName("snore"), rate: 1, gain: 0.6)
        case .candle:
            audio.play(SoundName("candle_light"))
            haptics.tap()
        case .win:
            audio.play(.win)
            haptics.success()
        case .star(let index):
            let sound = SoundName.star(index)
            audio.play(sound)
            haptics.play(forSound: sound.file)
        case .fail:
            audio.play(.fail)
            haptics.mistake()
        case .hint:
            audio.play(.hint)
            haptics.tap()
        case .panel:
            audio.play(.popup)
        case .unlock:
            audio.play(.unlock)
            haptics.thump()
        case .sound(let sound):
            audio.play(sound)
            haptics.play(forSound: sound.file)
        }
    }
}
