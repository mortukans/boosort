import Combine
import Foundation

struct GameSettings: Codable, Equatable {
    var musicOn: Bool = true
    var soundOn: Bool = true
    var hapticsOn: Bool = true
    var reminderOn: Bool = false
}

/// Everything a player would be sad to lose. Shared by all games; a game's own data goes in `blobs`.
struct SaveData: Codable, Equatable {
    static let currentVersion = 1

    var version: Int = SaveData.currentVersion
    var installedAt: Date = Date()
    var updatedAt: Date = Date()

    var coins: Int = 0
    var startCoinsGiven: Bool = false
    var boosters: [String: Int] = [:]

    var highestLevelFinished: Int = 0
    var stars: [Int: Int] = [:]
    var endlessRunsFinished: Int = 0
    var bestScores: [String: Int] = [:]

    var dailyDoneKeys: [String] = []
    var dailyStreak: Int = 0

    var lastGiftKey: String = ""
    var giftIndex: Int = 0
    var lastPassGiftKey: String = ""
    var freeHintsKey: String = ""
    var freeHintsUsed: Int = 0

    var ownedSkins: [String] = []
    var selectedSkin: String = ""
    var skinTryOutUsed: Bool = false

    var settings: GameSettings = GameSettings()
    var tutorialDone: Bool = false
    var reminderAsked: Bool = false
    var lastReviewAskAt: Date?
    var lastReviewVersion: String = ""

    /// Coin purchases already paid out, so a purchase is never paid twice or lost.
    var grantedTransactions: [String] = []
    /// JSON of the game's own save structs, by key.
    var blobs: [String: Data] = [:]

    init() {}

    enum CodingKeys: String, CodingKey {
        case version, installedAt, updatedAt, coins, startCoinsGiven, boosters
        case highestLevelFinished, stars, endlessRunsFinished, bestScores
        case dailyDoneKeys, dailyStreak, lastGiftKey, giftIndex, lastPassGiftKey, freeHintsKey, freeHintsUsed
        case ownedSkins, selectedSkin, skinTryOutUsed
        case settings, tutorialDone, reminderAsked, lastReviewAskAt, lastReviewVersion
        case grantedTransactions, blobs
    }

    /// Missing keys get their default, so old saves keep working when fields are added.
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        let start = SaveData()
        version = try box.decodeIfPresent(Int.self, forKey: .version) ?? 1
        installedAt = try box.decodeIfPresent(Date.self, forKey: .installedAt) ?? start.installedAt
        updatedAt = try box.decodeIfPresent(Date.self, forKey: .updatedAt) ?? start.updatedAt
        coins = try box.decodeIfPresent(Int.self, forKey: .coins) ?? 0
        startCoinsGiven = try box.decodeIfPresent(Bool.self, forKey: .startCoinsGiven) ?? false
        boosters = try box.decodeIfPresent([String: Int].self, forKey: .boosters) ?? [:]
        highestLevelFinished = try box.decodeIfPresent(Int.self, forKey: .highestLevelFinished) ?? 0
        stars = try box.decodeIfPresent([Int: Int].self, forKey: .stars) ?? [:]
        endlessRunsFinished = try box.decodeIfPresent(Int.self, forKey: .endlessRunsFinished) ?? 0
        bestScores = try box.decodeIfPresent([String: Int].self, forKey: .bestScores) ?? [:]
        dailyDoneKeys = try box.decodeIfPresent([String].self, forKey: .dailyDoneKeys) ?? []
        dailyStreak = try box.decodeIfPresent(Int.self, forKey: .dailyStreak) ?? 0
        lastGiftKey = try box.decodeIfPresent(String.self, forKey: .lastGiftKey) ?? ""
        giftIndex = try box.decodeIfPresent(Int.self, forKey: .giftIndex) ?? 0
        lastPassGiftKey = try box.decodeIfPresent(String.self, forKey: .lastPassGiftKey) ?? ""
        freeHintsKey = try box.decodeIfPresent(String.self, forKey: .freeHintsKey) ?? ""
        freeHintsUsed = try box.decodeIfPresent(Int.self, forKey: .freeHintsUsed) ?? 0
        ownedSkins = try box.decodeIfPresent([String].self, forKey: .ownedSkins) ?? []
        selectedSkin = try box.decodeIfPresent(String.self, forKey: .selectedSkin) ?? ""
        skinTryOutUsed = try box.decodeIfPresent(Bool.self, forKey: .skinTryOutUsed) ?? false
        settings = try box.decodeIfPresent(GameSettings.self, forKey: .settings) ?? GameSettings()
        tutorialDone = try box.decodeIfPresent(Bool.self, forKey: .tutorialDone) ?? false
        reminderAsked = try box.decodeIfPresent(Bool.self, forKey: .reminderAsked) ?? false
        lastReviewAskAt = try box.decodeIfPresent(Date.self, forKey: .lastReviewAskAt)
        lastReviewVersion = try box.decodeIfPresent(String.self, forKey: .lastReviewVersion) ?? ""
        grantedTransactions = try box.decodeIfPresent([String].self, forKey: .grantedTransactions) ?? []
        blobs = try box.decodeIfPresent([String: Data].self, forKey: .blobs) ?? [:]
    }

    /// Step old saves up one version at a time. Add `if version == 1 { ...; version = 2 }` when the format changes.
    mutating func migrate() {
        if version < SaveData.currentVersion {
            version = SaveData.currentVersion
        }
    }

    /// Two devices: keep the best of both. Coins take the higher number, so bought coins are never lost.
    /// The cost is that coins spent on one device can come back on the other; that favors the player on purpose.
    static func merged(_ first: SaveData, _ second: SaveData) -> SaveData {
        let newer = first.updatedAt >= second.updatedAt ? first : second
        let older = first.updatedAt >= second.updatedAt ? second : first
        var result = newer
        result.installedAt = min(newer.installedAt, older.installedAt)
        result.coins = max(newer.coins, older.coins)
        result.startCoinsGiven = newer.startCoinsGiven || older.startCoinsGiven
        result.boosters = newer.boosters.merging(older.boosters) { max($0, $1) }
        result.highestLevelFinished = max(newer.highestLevelFinished, older.highestLevelFinished)
        result.stars = newer.stars.merging(older.stars) { max($0, $1) }
        result.endlessRunsFinished = max(newer.endlessRunsFinished, older.endlessRunsFinished)
        result.bestScores = newer.bestScores.merging(older.bestScores) { max($0, $1) }
        result.dailyDoneKeys = Array(Set(newer.dailyDoneKeys).union(older.dailyDoneKeys)).sorted()
        result.dailyStreak = max(newer.dailyStreak, older.dailyStreak)
        result.lastGiftKey = max(newer.lastGiftKey, older.lastGiftKey)
        result.lastPassGiftKey = max(newer.lastPassGiftKey, older.lastPassGiftKey)
        result.ownedSkins = Array(Set(newer.ownedSkins).union(older.ownedSkins)).sorted()
        result.skinTryOutUsed = newer.skinTryOutUsed || older.skinTryOutUsed
        result.tutorialDone = newer.tutorialDone || older.tutorialDone
        result.reminderAsked = newer.reminderAsked || older.reminderAsked
        result.grantedTransactions = Array(Set(newer.grantedTransactions).union(older.grantedTransactions)).sorted()
        result.blobs = newer.blobs.merging(older.blobs) { current, _ in current }
        return result
    }
}

/// Loads, changes and writes the save file. Writes are atomic, and the last good file is kept as a backup.
@MainActor
final class SaveStore: ObservableObject {
    @Published private(set) var data: SaveData

    private let fileURL: URL
    private let backupURL: URL
    private let usesCloud: Bool
    private let cloudKey = "save_v1"
    private var pendingWrite: Task<Void, Never>?
    private var cloudObserver: NSObjectProtocol?

    /// - Parameter usesCloud: needs the iCloud key-value storage capability in Xcode. Leave false without it.
    init(folder: URL? = nil, usesCloud: Bool = false) {
        let base = folder
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        fileURL = base.appendingPathComponent("save.json")
        backupURL = base.appendingPathComponent("save.backup.json")
        self.usesCloud = usesCloud
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)

        var loaded = SaveStore.read(fileURL) ?? SaveStore.read(backupURL) ?? SaveData()
        loaded.migrate()
        data = loaded

        if usesCloud {
            startCloudSync()
        }
    }

    /// The only way to change the save. Writing to disk follows half a second later.
    func update(_ change: (inout SaveData) -> Void) {
        var copy = data
        change(&copy)
        guard copy != data else { return }
        copy.updatedAt = Date()
        data = copy
        scheduleWrite()
    }

    /// Writes now. Call when the app goes to the background. Returns false if the file could not be written.
    @discardableResult
    func flush() -> Bool {
        pendingWrite?.cancel()
        pendingWrite = nil
        do {
            let encoded = try SaveStore.encoder.encode(data)
            if SaveStore.read(fileURL) != nil {
                try? FileManager.default.removeItem(at: backupURL)
                try? FileManager.default.copyItem(at: fileURL, to: backupURL)
            }
            try encoded.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            if usesCloud {
                NSUbiquitousKeyValueStore.default.set(encoded, forKey: cloudKey)
            }
            return true
        } catch {
            return false
        }
    }

    /// Reads a game's own save struct, for example `save.value(GardenSave.self, key: "garden")`.
    func value<Value: Decodable>(_ type: Value.Type, key: String) -> Value? {
        guard let blob = data.blobs[key] else { return nil }
        return try? SaveStore.decoder.decode(type, from: blob)
    }

    func setValue<Value: Encodable>(_ value: Value, key: String) {
        guard let blob = try? SaveStore.encoder.encode(value) else { return }
        update { $0.blobs[key] = blob }
    }

    // MARK: Files

    private func scheduleWrite() {
        pendingWrite?.cancel()
        pendingWrite = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            if Task.isCancelled { return }
            self?.flush()
        }
    }

    nonisolated private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    nonisolated private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }

    nonisolated private static func read(_ url: URL) -> SaveData? {
        guard let raw = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(SaveData.self, from: raw)
    }

    // MARK: iCloud key-value storage

    private func startCloudSync() {
        cloudObserver = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.mergeFromCloud()
            }
        }
        NSUbiquitousKeyValueStore.default.synchronize()
        mergeFromCloud()
    }

    private func mergeFromCloud() {
        guard let raw = NSUbiquitousKeyValueStore.default.data(forKey: cloudKey),
              var remote = try? SaveStore.decoder.decode(SaveData.self, from: raw) else { return }
        remote.migrate()
        let result = SaveData.merged(data, remote)
        if result != data {
            data = result
            scheduleWrite()
        }
    }
}
