import Foundation

/// Boo Sort's purchase perks that live in the save: jar styles from the pass, and the one-time try-out of a style.
/// The board reads `BooProgress.jarStyle`, so these functions only change that field.
///
/// - Pass styles (BooRules.passJars: silver, gold, opal) are usable only while the pass is active. They are never
///   added to `ownedJarStyles`. When the pass ends, a pass style in use goes back to "classic"
///   (AdDirector watches Store.isPass and calls `passChanged`).
/// - Try-out (rewarded, one time ever): the style is used for the next level only. AdDirector.levelEnded calls
///   `endTryOut`, which puts the player's own style back.
@MainActor
enum BooPerks {
    static let classic = "classic"
    private static let stateKey = "boosort.perks"

    private struct State: Codable, Equatable {
        /// The style to put back after a try-out level. Nil when no try-out is running.
        var tryOutRestore: String?
        var tryOutStyle: String?

        init() {}

        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: CodingKeys.self)
            tryOutRestore = try box.decodeIfPresent(String.self, forKey: .tryOutRestore)
            tryOutStyle = try box.decodeIfPresent(String.self, forKey: .tryOutStyle)
        }

        enum CodingKeys: String, CodingKey {
            case tryOutRestore, tryOutStyle
        }
    }

    // MARK: Reading

    static func progress(_ save: SaveStore) -> BooProgress {
        return save.value(BooProgress.self, key: BooProgress.key) ?? BooProgress()
    }

    static func isPassStyle(_ style: String) -> Bool {
        return BooRules.passJars.contains(style)
    }

    /// May the player use this style right now (without a try-out)?
    static func isOwned(_ style: String, progress: BooProgress, isPass: Bool) -> Bool {
        if style == classic { return true }
        if isPassStyle(style) { return isPass }
        return progress.ownedJarStyles.contains(style)
    }

    /// The style being tried out right now, if any.
    static func tryOutStyle(save: SaveStore) -> String? {
        let state = save.value(State.self, key: stateKey) ?? State()
        return state.tryOutRestore == nil ? nil : state.tryOutStyle
    }

    // MARK: Changing

    /// Pass styles go back to classic when the pass is not active.
    static func passChanged(isPass: Bool, save: SaveStore) {
        guard !isPass else { return }
        var current = progress(save)
        guard isPassStyle(current.jarStyle), tryOutStyle(save: save) != current.jarStyle else { return }
        current.jarStyle = classic
        save.setValue(current, key: BooProgress.key)
    }

    /// Puts a style in use. Returns false if the player may not use it.
    @discardableResult
    static func use(_ style: String, save: SaveStore, isPass: Bool) -> Bool {
        var current = progress(save)
        guard isOwned(style, progress: current, isPass: isPass) else { return false }
        endTryOut(save: save)
        current = progress(save)
        current.jarStyle = style
        save.setValue(current, key: BooProgress.key)
        return true
    }

    /// Buys a style for coins and puts it in use. False if coins are short or it cannot be bought.
    @discardableResult
    static func buy(_ style: String, price: Int, economy: Economy, save: SaveStore) -> Bool {
        guard !isPassStyle(style), style != classic else { return false }
        var current = progress(save)
        if current.ownedJarStyles.contains(style) { return true }
        guard economy.spend(coins: price, for: "jar_\(style)") else { return false }
        current = progress(save)
        current.ownedJarStyles.append(style)
        save.setValue(current, key: BooProgress.key)
        endTryOut(save: save)
        current = progress(save)
        current.jarStyle = style
        save.setValue(current, key: BooProgress.key)
        return true
    }

    /// Has the one try-out of a lifetime been used?
    static func isTryOutUsed(save: SaveStore) -> Bool {
        return save.data.skinTryOutUsed
    }

    /// Call only after an `.earned` rewarded ad (RewardedPlacement.skinTryOut). Then start the next level.
    static func startTryOut(_ style: String, save: SaveStore) {
        var state = save.value(State.self, key: stateKey) ?? State()
        var current = progress(save)
        if state.tryOutRestore == nil {
            state.tryOutRestore = current.jarStyle
        }
        state.tryOutStyle = style
        save.setValue(state, key: stateKey)
        save.update { $0.skinTryOutUsed = true }
        current.jarStyle = style
        save.setValue(current, key: BooProgress.key)
    }

    /// Puts the player's own style back after the try-out level. Safe to call any time.
    static func endTryOut(save: SaveStore) {
        let state = save.value(State.self, key: stateKey) ?? State()
        guard let restore = state.tryOutRestore else { return }
        save.setValue(State(), key: stateKey)
        var current = progress(save)
        current.jarStyle = restore
        save.setValue(current, key: BooProgress.key)
    }
}
